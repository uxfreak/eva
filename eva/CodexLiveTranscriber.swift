//
//  CodexLiveTranscriber.swift
//  eva
//
//  PURPOSE: Live dictation over ChatGPT's dictation stream with the user's Codex sign-in (spec §6.7).
//           Unlike Gemini Live in manual-VAD mode, it sends words while you are still speaking.
//  PROTOCOL: docs/codex-reference/codex_stream.mjs (tested 30 Nov 2026): session.start → session.started,
//            audio.append (base64 PCM16 mono), transcript.segment/final per utterance, session.close →
//            session.updated{status: closed}.
//  INVARIANTS: Reads ~/.codex/auth.json per session, never refreshes tokens, never logs them.
//              Final text = per utterance the highest-revision final (else latest segment), joined in order.
//

@preconcurrency import AVFoundation
import Foundation

/// What the coordinator needs from any live (streaming) transcriber.
@MainActor
protocol LiveDictationTranscriber: AnyObject {
    var onInterim: ((String) -> Void)? { get set }
    func startStreaming(inputFormat: AVAudioFormat, mode: GeminiTranscriptionMode, languageCode: String) async throws
    func feedBuffer(_ buffer: AVAudioPCMBuffer) async throws
    func stopStreaming() async throws -> String
    func cancel()
}

extension GeminiLiveTranscriber: LiveDictationTranscriber {}

enum CodexLiveError: LocalizedError {
    case notSignedIn
    case startTimedOut
    case finishTimedOut
    case server(String)
    case closed(String)
    case cancelled
    case empty

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "No ChatGPT sign-in found; open Codex and sign in"
        case .startTimedOut: "Codex dictation did not start in time"
        case .finishTimedOut: "Codex dictation did not finish in time"
        case .server(let message): "Codex dictation failed: \(message)"
        case .closed(let reason): "Codex dictation closed: \(reason)"
        case .cancelled: "Codex dictation was cancelled"
        case .empty: "Codex returned no text"
        }
    }
}

@MainActor
final class CodexLiveTranscriber: LiveDictationTranscriber {
    var onInterim: ((String) -> Void)?

    private struct Utterance {
        let id: String
        var final: (revision: Int, text: String)?
        var partial: (revision: Int, text: String)?
    }

    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var encoder: GeminiLiveAudioEncoder?
    private var utterances: [Utterance] = []
    private var started = false
    private var closed = false
    private var failure: Error?
    private var startWaiters: [CheckedContinuation<Void, Error>] = []
    private var closeWaiters: [CheckedContinuation<Void, Error>] = []

    // MARK: - Lifecycle

    func startStreaming(inputFormat: AVAudioFormat, mode: GeminiTranscriptionMode, languageCode: String) async throws {
        guard let credential = CodexCredential.load() else { throw CodexLiveError.notSignedIn }
        encoder = try GeminiLiveAudioEncoder(inputFormat: inputFormat)

        var request = URLRequest(url: URL(string: "wss://chatgpt.com/backend-api/dictation/stream?dictation_surface=composer&client_type=desktop")!)
        request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
        if let account = credential.accountID { request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id") }
        request.setValue("chatgpt-dictation, codex-desktop", forHTTPHeaderField: "Sec-WebSocket-Protocol")
        request.setValue(Locale.preferredLanguages.first ?? "en-US", forHTTPHeaderField: "Accept-Language")
        request.timeoutInterval = 10

        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        let session = URLSession(configuration: configuration)
        let socket = session.webSocketTask(with: request)
        self.session = session
        self.socket = socket
        socket.resume()
        receiveTask = Task { [weak self] in await self?.receiveLoop(socket) }

        let config: [String: Any] = [
            "language": languageCode.isEmpty ? NSNull() : languageCode,
            "input_audio_format": "pcm16",
            "sample_rate_hz": 16_000,
            "num_channels": 1,
            "max_buffer_size_bytes": 4_194_304,
            "max_utterance_duration_ms": 30_000,
            "session_ttl_ms": 300_000,
            "provider_mode": "streaming_sse",
            "transcript_delivery_mode": "segment",
            "vad": ["type": "server_vad", "threshold": 0.5, "prefix_padding_ms": 300, "silence_duration_ms": 500],
        ]
        try await send([
            "type": "session.start",
            "dictation_session_id": UUID().uuidString.lowercased(),
            "attempt_id": UUID().uuidString.lowercased(),
            "config": config,
        ])
        try await waitFor(.start, timeout: .seconds(10), timeoutError: .startTimedOut)
        logInfo("CodexLiveTranscriber: session started")
    }

    func feedBuffer(_ buffer: AVAudioPCMBuffer) async throws {
        if let failure { throw failure }
        guard let encoder else { throw CodexLiveError.cancelled }
        let pcm = try encoder.encode(buffer)
        guard !pcm.isEmpty else { return }
        try await send(["type": "audio.append", "audio": pcm.base64EncodedString()])
    }

    func stopStreaming() async throws -> String {
        if let failure { throw failure }
        if let tail = try? encoder?.flush(), !tail.isEmpty {
            try await send(["type": "audio.append", "audio": tail.base64EncodedString()])
        }
        try await send(["type": "session.close"])
        try await waitFor(.close, timeout: .seconds(8), timeoutError: .finishTimedOut)
        let text = transcript(includePartials: false).isEmpty ? transcript(includePartials: true) : transcript(includePartials: false)
        teardown()
        guard !text.isEmpty else { throw CodexLiveError.empty }
        return text
    }

    func cancel() {
        fail(CodexLiveError.cancelled)
        teardown()
    }

    // MARK: - Wire

    private func send(_ object: [String: Any]) async throws {
        guard let socket else { throw failure ?? CodexLiveError.cancelled }
        let data = try JSONSerialization.data(withJSONObject: object)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }

    private func receiveLoop(_ socket: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await socket.receive()
                let data: Data
                switch message {
                case .string(let text): data = Data(text.utf8)
                case .data(let bytes): data = bytes
                @unknown default: continue
                }
                guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                handle(event)
            } catch {
                if !closed { fail(CodexLiveError.closed(error.localizedDescription)) }
                return
            }
        }
    }

    private func handle(_ event: [String: Any]) {
        switch event["type"] as? String {
        case "session.started":
            started = true
            resume(&startWaiters)
        case "transcript.segment", "transcript.final":
            guard let id = event["utterance_id"] as? String else { return }
            let revision = event["revision"] as? Int ?? 0
            let text = (event["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let index = utterances.firstIndex { $0.id == id } ?? {
                utterances.append(Utterance(id: id))
                return utterances.count - 1
            }()
            if event["type"] as? String == "transcript.final" {
                if revision >= (utterances[index].final?.revision ?? 0) {
                    utterances[index].final = (revision, text)
                    utterances[index].partial = nil
                }
            } else if utterances[index].final == nil, revision >= (utterances[index].partial?.revision ?? 0) {
                utterances[index].partial = (revision, text)
            }
            onInterim?(transcript(includePartials: true))
        case "session.updated":
            if let session = event["session"] as? [String: Any], session["status"] as? String == "closed" {
                closed = true
                resume(&closeWaiters)
            }
        case "transcript.failed":
            fail(CodexLiveError.server(errorMessage(event)))
        case "session.error":
            if event["fatal"] as? Bool == true { fail(CodexLiveError.server(errorMessage(event))) }
        default:
            break
        }
    }

    private func errorMessage(_ event: [String: Any]) -> String {
        let error = event["error"] as? [String: Any]
        return [error?["code"] as? String, error?["message"] as? String].compactMap { $0 }.joined(separator: ": ")
    }

    private func transcript(includePartials: Bool) -> String {
        utterances.compactMap { $0.final?.text ?? (includePartials ? $0.partial?.text : nil) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Waiting

    private enum Wait { case start, close }

    private func waitFor(_ wait: Wait, timeout: Duration, timeoutError: CodexLiveError) async throws {
        if let failure { throw failure }
        if wait == .start ? started : closed { return }
        let timer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.fail(timeoutError)
        }
        defer { timer.cancel() }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            if let failure = self.failure {
                continuation.resume(throwing: failure)
            } else if wait == .start {
                self.startWaiters.append(continuation)
            } else {
                self.closeWaiters.append(continuation)
            }
        }
    }

    private func resume(_ waiters: inout [CheckedContinuation<Void, Error>]) {
        let pending = waiters
        waiters = []
        pending.forEach { $0.resume() }
    }

    private func fail(_ error: Error) {
        guard failure == nil else { return }
        failure = error
        let pending = startWaiters + closeWaiters
        startWaiters = []
        closeWaiters = []
        pending.forEach { $0.resume(throwing: error) }
        if (error as? CodexLiveError).map({ if case .cancelled = $0 { return false } else { return true } }) ?? true {
            logWarning("CodexLiveTranscriber: \(error.localizedDescription)")
        }
    }

    private func teardown() {
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .normalClosure, reason: nil)
        socket = nil
        session?.invalidateAndCancel()
        session = nil
        encoder = nil
    }
}
