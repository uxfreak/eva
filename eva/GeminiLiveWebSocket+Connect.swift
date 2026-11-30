//
//  GeminiLiveWebSocket+Connect.swift
//  eva
//
//  PURPOSE: Perform the TLS and WebSocket upgrade and return only when transport is ready.
//  PURE: No. Opens a network connection.
//  IN: The authenticated wss URL captured by GeminiLiveWebSocket.
//  OUT: A ready transport or GeminiLiveTranscriptionError.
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

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                connection.stateUpdateHandler = { state in
                    switch state {
                    case .setup: self.diagnosticHandler?("setup")
                    case .preparing: self.diagnosticHandler?("preparing")
                    case .ready: self.diagnosticHandler?("ready")
                    case .waiting(let error):
                        self.diagnosticHandler?("waiting: \(error.localizedDescription)")
                    case .failed(let error):
                        self.diagnosticHandler?("failed: \(error.localizedDescription)")
                    case .cancelled: self.diagnosticHandler?("cancelled")
                    @unknown default: self.diagnosticHandler?("unknown")
                    }
                    switch state {
                    case .ready:
                        connection.stateUpdateHandler = nil
                        continuation.resume()
                    case .failed(let error):
                        connection.stateUpdateHandler = nil
                        continuation.resume(
                            throwing: GeminiLiveTranscriptionError.connectionFailed(error.localizedDescription)
                        )
                    case .cancelled:
                        connection.stateUpdateHandler = nil
                        continuation.resume(throwing: GeminiLiveTranscriptionError.cancelled)
                    default:
                        break
                    }
                }
                connection.start(queue: queue)
            }
        } onCancel: {
            connection.cancel()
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
