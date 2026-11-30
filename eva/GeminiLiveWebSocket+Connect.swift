//
//  GeminiLiveWebSocket+Connect.swift
//  eva
//
//  PURPOSE: Perform the TLS and WebSocket upgrade and return only when transport is ready.
//  PURE: No. Opens a network connection.
//  IN: The authenticated wss URL captured by GeminiLiveWebSocket.
//  OUT: A ready transport or GeminiLiveTranscriptionError.
//  INVARIANTS: The connect continuation resumes exactly once; .waiting (no network path)
//  fails the connect instead of hanging; a task cancelled before start never opens a socket.
//

@preconcurrency import Network
import Foundation

extension GeminiLiveWebSocket {
    func connect() async throws {
        guard url.scheme == "wss", let host = url.host else {
            throw GeminiLiveTranscriptionError.invalidCommand
        }

        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.connectionTimeout = 8
        let parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: tcpOptions)
        let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? 443)) ?? .https
        let connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: port,
            using: parameters
        )
        self.connection = connection

        try Task.checkCancellation()
        let gate = GeminiLiveConnectGate()
        let queue = self.queue
        let diagnosticHandler = self.diagnosticHandler

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                queue.async {
                    guard gate.install(continuation) else { return }
                    connection.stateUpdateHandler = { state in
                        diagnosticHandler?(describeGeminiLiveConnectState(state))
                        switch state {
                        case .ready:
                            connection.stateUpdateHandler = nil
                            gate.resume(with: .success(()))
                        case .waiting(let error), .failed(let error):
                            // Network.framework parks in .waiting indefinitely while the path is
                            // unavailable; during connect that is a failure, not a pause.
                            connection.stateUpdateHandler = nil
                            connection.cancel()
                            gate.resume(with: .failure(
                                GeminiLiveTranscriptionError.connectionFailed(error.localizedDescription)
                            ))
                        case .cancelled:
                            connection.stateUpdateHandler = nil
                            gate.resume(with: .failure(GeminiLiveTranscriptionError.cancelled))
                        default:
                            break
                        }
                    }
                    connection.start(queue: queue)
                }
            }
        } onCancel: {
            queue.async {
                connection.cancel()
                gate.resume(with: .failure(GeminiLiveTranscriptionError.cancelled))
            }
        }

        var generator = SystemRandomNumberGenerator()
        let nonce = Data((0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        let handshake = try makeGeminiWebSocketHandshake(url: url, nonce: nonce)
        try await sendBytes(handshake.request)

        let delimiter = Data("\r\n\r\n".utf8)
        while inboundBuffer.range(of: delimiter) == nil {
            guard inboundBuffer.count < 32_768 else {
                throw GeminiLiveTranscriptionError.connectionFailed("WebSocket upgrade response was too large")
            }
            inboundBuffer.append(try await readBytes())
        }

        guard let boundary = inboundBuffer.range(of: delimiter) else {
            throw GeminiLiveTranscriptionError.connectionFailed("Incomplete WebSocket upgrade response")
        }
        let headerEnd = boundary.upperBound
        let headerData = inboundBuffer.subdata(in: 0..<headerEnd)
        inboundBuffer.removeSubrange(0..<headerEnd)
        try validateGeminiWebSocketHandshake(
            headerData: headerData,
            expectedAccept: handshake.expectedAccept
        )
        diagnosticHandler?("upgrade accepted")
    }
}

/// Resumes the connect continuation exactly once. Every member is touched only on the
/// WebSocket's serial queue, so cancellation that races `start` is ordered deterministically.
private nonisolated final class GeminiLiveConnectGate: @unchecked Sendable {
    private var continuation: CheckedContinuation<Void, any Error>?
    private var resolved = false

    /// Returns false when cancellation already resolved the connect before it started.
    func install(_ continuation: CheckedContinuation<Void, any Error>) -> Bool {
        guard !resolved else {
            continuation.resume(throwing: GeminiLiveTranscriptionError.cancelled)
            return false
        }
        self.continuation = continuation
        return true
    }

    func resume(with result: Result<Void, any Error>) {
        guard !resolved else { return }
        resolved = true
        continuation?.resume(with: result)
        continuation = nil
    }
}

private nonisolated func describeGeminiLiveConnectState(_ state: NWConnection.State) -> String {
    switch state {
    case .setup: return "setup"
    case .preparing: return "preparing"
    case .ready: return "ready"
    case .waiting(let error): return "waiting: \(error.localizedDescription)"
    case .failed(let error): return "failed: \(error.localizedDescription)"
    case .cancelled: return "cancelled"
    @unknown default: return "unknown"
    }
}
