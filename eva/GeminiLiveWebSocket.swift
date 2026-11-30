//
//  GeminiLiveWebSocket.swift
//  eva
//
//  PURPOSE: Carry one Gemini Live session over URLSessionWebSocketTask.
//  DOES NOT OWN: Live protocol commands, session state, or credentials beyond
//  the short-lived token already embedded in `url`.
//  INPUTS: The constrained Live WebSocket URL; outbound text messages.
//  OUTPUTS: Inbound message payloads; typed failures carrying close code/reason.
//  INVARIANTS: connect() resumes exactly once (open, failure or cancel);
//  cancel() is idempotent and makes every pending call throw; nothing is
//  cached or written to disk.
//
//  URLSession provides framing, masking, fragmentation, ping/pong, the close
//  handshake and system proxy support. It replaced a hand-written RFC 6455
//  client over NWConnection (30 Nov 2026).
//

import Foundation

nonisolated final class GeminiLiveWebSocket: NSObject, @unchecked Sendable {
    typealias DiagnosticHandler = @Sendable (String) -> Void

    let url: URL
    let diagnosticHandler: DiagnosticHandler?

    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var openContinuation: CheckedContinuation<Void, any Error>?
    private var openOutcome: Result<Void, GeminiLiveTranscriptionError>?
    private var isCancelled = false

    init(url: URL, diagnosticHandler: DiagnosticHandler? = nil) {
        self.url = url
        self.diagnosticHandler = diagnosticHandler
    }

    /// Open the socket; returns once the server accepted the upgrade.
    func connect() async throws {
        try Task.checkCancellation()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 30
        // Bounds the socket's whole life, so it must outlast any dictation.
        configuration.timeoutIntervalForResource = 3_600
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = 16 * 1_024 * 1_024

        guard install(session: session, task: task) else {
            session.invalidateAndCancel()
            throw GeminiLiveTranscriptionError.cancelled
        }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                lock.lock()
                if let openOutcome {
                    lock.unlock()
                    continuation.resume(with: openOutcome.mapError { $0 as any Error })
                    return
                }
                openContinuation = continuation
                lock.unlock()
                diagnosticHandler?("connecting")
                task.resume()
            }
        } onCancel: {
            self.cancel()
        }
    }

    func send(text: String) async throws {
        guard let task = currentTask() else { throw GeminiLiveTranscriptionError.cancelled }
        do {
            try await task.send(.string(text))
        } catch {
            throw failure(for: task, underlying: error)
        }
    }

    /// Next inbound message payload (text frames as UTF-8 bytes).
    func receive() async throws -> Data {
        guard let task = currentTask() else { throw GeminiLiveTranscriptionError.cancelled }
        do {
            switch try await task.receive() {
            case .string(let text):
                return Data(text.utf8)
            case .data(let data):
                return data
            @unknown default:
                throw GeminiLiveTranscriptionError.connectionFailed("Unsupported WebSocket message")
            }
        } catch let error as GeminiLiveTranscriptionError {
            throw error
        } catch {
            throw failure(for: task, underlying: error)
        }
    }

    func cancel() {
        lock.lock()
        isCancelled = true
        let task = self.task
        let session = self.session
        self.task = nil
        self.session = nil
        lock.unlock()
        task?.cancel(with: .normalClosure, reason: nil)
        session?.invalidateAndCancel()
        resolveOpen(.failure(.cancelled))
    }

    /// False when cancel() already ran; the caller then discards the session.
    private func install(session: URLSession, task: URLSessionWebSocketTask) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !isCancelled else { return false }
        self.session = session
        self.task = task
        return true
    }

    private func currentTask() -> URLSessionWebSocketTask? {
        lock.lock()
        defer { lock.unlock() }
        return isCancelled ? nil : task
    }

    private func resolveOpen(_ outcome: Result<Void, GeminiLiveTranscriptionError>) {
        lock.lock()
        guard openOutcome == nil else {
            lock.unlock()
            return
        }
        openOutcome = outcome
        let continuation = openContinuation
        openContinuation = nil
        lock.unlock()
        continuation?.resume(with: outcome.mapError { $0 as any Error })
    }

    /// Prefer the server's close code and reason, which is where Live reports
    /// quota, policy and model errors.
    private func failure(for task: URLSessionWebSocketTask, underlying: Error) -> GeminiLiveTranscriptionError {
        lock.lock()
        let cancelled = isCancelled
        lock.unlock()
        if cancelled { return .cancelled }
        if task.closeCode != .invalid {
            let close = describeGeminiWebSocketClose(code: task.closeCode.rawValue, reason: task.closeReason)
            return .connectionFailed(close.description)
        }
        if let response = task.response as? HTTPURLResponse, response.statusCode != 101 {
            return .connectionFailed("WebSocket upgrade rejected: HTTP \(response.statusCode)")
        }
        return .connectionFailed(underlying.localizedDescription)
    }
}

nonisolated extension GeminiLiveWebSocket: URLSessionWebSocketDelegate {
    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        diagnosticHandler?("upgrade accepted")
        resolveOpen(.success(()))
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        let close = describeGeminiWebSocketClose(code: closeCode.rawValue, reason: reason)
        diagnosticHandler?(close.description)
        resolveOpen(.failure(.connectionFailed(close.description)))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        diagnosticHandler?("failed: \(error.localizedDescription)")
        if let response = task.response as? HTTPURLResponse, response.statusCode != 101 {
            resolveOpen(.failure(.connectionFailed("WebSocket upgrade rejected: HTTP \(response.statusCode)")))
        } else {
            resolveOpen(.failure(.connectionFailed(error.localizedDescription)))
        }
    }
}
