//
//  AnthropicTranscriber.swift
//  eva
//
//  Cloud transcription via Anthropic's voice_stream WebSocket API (Deepgram Nova 3).
//  Streams 16kHz PCM audio to wss://api.anthropic.com/api/ws/speech_to_text/voice_stream
//  and returns real-time transcription results.
//
//  Requires a valid Anthropic OAuth access token (from Claude Code authentication).
//

@preconcurrency import AVFoundation
import Combine
import Foundation
import LocalAuthentication

enum AnthropicTranscriberError: LocalizedError {
    case noToken
    case connectionFailed(String)
    case transcriptionFailed(String)

    var errorDescription: String? {
        switch self {
        case .noToken:
            return "No Anthropic OAuth token configured. Authenticate via Claude Code first."
        case .connectionFailed(let msg):
            return "Voice stream connection failed: \(msg)"
        case .transcriptionFailed(let msg):
            return "Cloud transcription failed: \(msg)"
        }
    }
}

@MainActor
final class AnthropicTranscriber: ObservableObject {
    static let shared = AnthropicTranscriber()

    // MARK: - Settings Keys

    static let enabledKey = TranscriptionBackend.legacyAnthropicEnabledKey
    static let tokenKey = "anthropicOAuthToken"

    /// Whether Anthropic cloud STT is enabled (feature flag)
    var isEnabled: Bool {
        loadTranscriptionBackend() == .anthropic
    }

    /// Credential state is cached so SwiftUI rendering never performs a
    /// privileged Keychain read (which can display an authorization prompt).
    @Published private(set) var hasToken = false
    @Published private(set) var statusText: String = "Not configured"

    private var cachedToken: String?

    private var webSocketTask: URLSessionWebSocketTask?
    private var webSocketSession: URLSession?
    private var receiveTask: Task<Void, Never>?
    private var keepaliveTimer: Timer?
    private var accumulated: String = ""
    private var lastInterim: String = ""
    private var finalized = false
    private var finalizing = false
    /// Monotonic count of transcript endpoints received during this session.
    /// Finalization snapshots this value before CloseStream so an endpoint from
    /// an earlier sentence cannot be mistaken for the final endpoint.
    private var endpointRevision: UInt64 = 0
    private var sessionFailure: String?

    /// Bumped by every cleanup. Work that awaited across a cleanup (an old
    /// session's stop, a late send callback) sees a different generation and
    /// must not touch the newer session's socket or state.
    private var generation: UInt64 = 0

    // PCM conversion state
    private var converter: AVAudioConverter?
    private var targetFormat: AVAudioFormat?

    private init() {
        if isEnabled {
            refreshCredential(allowInteraction: false)
        } else {
            statusText = "Disabled"
        }
    }

    // MARK: - Token Resolution

    /// Resolve the token from memory. Keychain access is performed only by
    /// refreshCredential(), never as a side effect of a status check.
    private func resolveToken() -> String? {
        if let cachedToken, !cachedToken.isEmpty {
            return cachedToken
        }

        // 1. Explicit token in UserDefaults
        let stored = UserDefaults.standard.string(forKey: Self.tokenKey)
        if let stored, !stored.isEmpty {
            cachedToken = stored
            hasToken = true
            return stored
        }

        return nil
    }

    /// Refresh the credential immediately before recording. Claude Code rotates
    /// OAuth access tokens while Eva is running, so a process-lifetime token
    /// cache is not a valid source of truth.
    func prepareForRecording() {
        guard isEnabled else { return }
        refreshCredential(allowInteraction: false)
    }

    /// Refresh credential state. Passive checks explicitly forbid macOS from
    /// presenting authentication UI; interaction is reserved for a user action.
    func refreshCredential(allowInteraction: Bool) {
        if let stored = UserDefaults.standard.string(forKey: Self.tokenKey), !stored.isEmpty {
            cachedToken = stored
            hasToken = true
            statusText = "Ready"
            return
        }

        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecAttrAccount as String: NSUserName(),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        // A passive refresh must never summon a password dialog. For an
        // explicit user action, omit the context and allow Security.framework
        // to use its normal interaction policy.
        var authenticationContext: LAContext?
        if !allowInteraction {
            let context = LAContext()
            context.interactionNotAllowed = true
            authenticationContext = context
            query[kSecUseAuthenticationContext as String] = context
        }

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        _ = authenticationContext // Keep it alive through SecItemCopyMatching.

        guard status == errSecSuccess, let data = result as? Data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else {
            cachedToken = nil
            hasToken = false
            statusText = status == errSecInteractionNotAllowed ? "Authorization needed" : "No token"
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown Keychain error"
            logWarning("Anthropic credential unavailable (status=\(status), interaction=\(allowInteraction ? "allowed" : "disabled")): \(message)")
            return
        }

        let credentialChanged = cachedToken != token
        cachedToken = token
        hasToken = true
        statusText = "Ready"
        if credentialChanged {
            logInfo("Anthropic credential refreshed from Keychain")
        }
    }

    func setEnabled(_ enabled: Bool) {
        saveTranscriptionBackend(enabled ? .anthropic : .local)
        if enabled {
            refreshCredential(allowInteraction: true)
        } else {
            cachedToken = nil
            hasToken = false
            statusText = "Disabled"
        }
    }

    // MARK: - Streaming Transcription

    /// Start a streaming transcription session. Audio from AVAudioEngine is converted
    /// to 16kHz 16-bit PCM and streamed to the Anthropic voice_stream endpoint.
    func startStreaming(inputFormat: AVAudioFormat) async throws {
        guard let token = resolveToken() else {
            throw AnthropicTranscriberError.noToken
        }

        cleanup()

        // Set up PCM converter: hardware format → 16kHz 16-bit mono
        let pcmFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16000,
            channels: 1,
            interleaved: true
        )!
        self.targetFormat = pcmFormat

        if inputFormat.sampleRate != 16000 || inputFormat.channelCount != 1 ||
           inputFormat.commonFormat != .pcmFormatInt16 {
            self.converter = AVAudioConverter(from: inputFormat, to: pcmFormat)
        } else {
            self.converter = nil
        }

        // Reset state
        accumulated = ""
        lastInterim = ""
        finalized = false
        finalizing = false
        endpointRevision = 0
        sessionFailure = nil

        // Connect WebSocket
        let params = [
            "encoding=linear16",
            "sample_rate=16000",
            "channels=1",
            "endpointing_ms=300",
            "utterance_end_ms=1000",
            "language=en",
            "use_conversation_engine=true",
            "stt_provider=deepgram-nova3",
        ].joined(separator: "&")

        let url = URL(string: "wss://api.anthropic.com/api/ws/speech_to_text/voice_stream?\(params)")!
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("eva-macos/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("cli", forHTTPHeaderField: "x-app")

        // Voice audio is transient and must never create an on-disk HTTP cache
        // or cookie store. This also keeps Eva out of cache-purge workflows.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        // For a WebSocket task the resource timeout bounds the socket's whole
        // life, so it must outlast the longest dictation. Liveness is covered by
        // the 8 s keepalive and by failure callbacks.
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 600
        let session = URLSession(configuration: configuration)
        let ws = session.webSocketTask(with: request)
        self.webSocketSession = session
        self.webSocketTask = ws
        ws.resume()

        // Send initial KeepAlive
        try await ws.send(.string("{\"type\":\"KeepAlive\"}"))
        logInfo("AnthropicTranscriber: WebSocket transport ready; awaiting server messages")

        // Start keepalive timer
        startKeepalive()

        // Start receiving messages
        receiveTask = Task { [weak self] in
            await self?.receiveMessages(from: ws)
        }
    }

    /// Feed an audio buffer from AVAudioEngine to the WebSocket.
    func feedBuffer(_ buffer: AVAudioPCMBuffer) {
        guard let ws = webSocketTask, !finalized, sessionFailure == nil else { return }

        let pcmData: Data
        if let converter = self.converter, let targetFormat = self.targetFormat {
            // Convert to 16kHz 16-bit mono
            let frameCapacity = AVAudioFrameCount(
                Double(buffer.frameLength) * (16000.0 / buffer.format.sampleRate)
            )
            guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: max(frameCapacity, 1)) else { return }

            var error: NSError?
            var suppliedInput = false
            let conversionStatus = converter.convert(to: converted, error: &error) { _, outStatus in
                guard !suppliedInput else {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                suppliedInput = true
                outStatus.pointee = .haveData
                return buffer
            }
            guard error == nil, conversionStatus != .error else {
                logError("AnthropicTranscriber: audio conversion failed")
                return
            }

            pcmData = Data(
                bytes: converted.int16ChannelData![0],
                count: Int(converted.frameLength) * 2
            )
        } else {
            // Already in target format
            guard let int16Data = buffer.int16ChannelData else { return }
            pcmData = Data(bytes: int16Data[0], count: Int(buffer.frameLength) * 2)
        }

        ws.send(.data(pcmData)) { error in
            if let error {
                Task { @MainActor [weak self] in
                    guard let self, self.webSocketTask === ws else { return }
                    self.failSession("audio send failed: \(error.localizedDescription)")
                }
            }
        }
    }

    /// Stop streaming and return the final accumulated transcript.
    func stopStreaming() async -> String {
        guard !finalizing else { return accumulated }
        finalizing = true
        let sessionGeneration = generation

        logInfo("AnthropicTranscriber: finalizing...")

        // A server or transport failure is terminal. Waiting for an endpoint
        // message after the socket has already failed only adds three seconds
        // before the coordinator can use the local backup recording.
        if let sessionFailure {
            logWarning("AnthropicTranscriber: skipping endpoint wait after failure: \(sessionFailure)")
            cleanup()
            return ""
        }

        // Require an endpoint newer than any sentence endpoint already seen.
        // A session-level boolean is insufficient here: on long dictations an
        // earlier pause may have produced an endpoint minutes before release.
        let endpointRevisionBeforeClose = endpointRevision

        // Send CloseStream
        if let ws = webSocketTask {
            try? await ws.send(.string("{\"type\":\"CloseStream\"}"))
            guard generation == sessionGeneration else { return "" }
            finalized = true
        }

        // Wait briefly for the endpoint message. Polling actor-owned state avoids
        // continuation races when the endpoint arrives before registration.
        // Poll frequently enough that an endpoint which has already arrived is
        // reflected promptly. Keep the same three-second safety ceiling while
        // reducing avoidable post-transcription scheduling latency.
        for _ in 0..<120 where endpointRevision == endpointRevisionBeforeClose {
            guard !Task.isCancelled else { break }
            try? await Task.sleep(for: .milliseconds(25))
        }
        // Cancelled or superseded while waiting: this stop no longer owns the
        // transcriber, so it must not clean up a newer session.
        guard generation == sessionGeneration else { return "" }

        if endpointRevision == endpointRevisionBeforeClose {
            logWarning("AnthropicTranscriber: final endpoint timed out after CloseStream")
        }

        if !lastInterim.isEmpty {
            accumulated += (accumulated.isEmpty ? "" : " ") + lastInterim
            lastInterim = ""
        }

        let result = accumulated
        cleanup()
        logInfo("AnthropicTranscriber: finalized with \(result.count) chars")
        return result
    }

    /// Cancel without waiting for results.
    func cancel() {
        cleanup()
    }

    // MARK: - WebSocket Message Handling

    private func receiveMessages(from ws: URLSessionWebSocketTask) async {
        while !Task.isCancelled && (!finalized || finalizing) {
            do {
                let message = try await ws.receive()
                switch message {
                case .string(let text):
                    handleMessage(text)
                case .data(let data):
                    if let text = String(data: data, encoding: .utf8) {
                        handleMessage(text)
                    }
                @unknown default:
                    break
                }
            } catch {
                if !finalized && !Task.isCancelled {
                    failSession("receive failed: \(error.localizedDescription)")
                }
                break
            }
        }
    }

    private func handleMessage(_ text: String) {
        guard let data = text.data(using: .utf8),
              let msg = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = msg["type"] as? String else { return }

        switch type {
        case "TranscriptText":
            guard let transcript = msg["data"] as? String, !transcript.isEmpty else { return }
            lastInterim = transcript

        case "TranscriptEndpoint":
            if !lastInterim.isEmpty {
                accumulated += (accumulated.isEmpty ? "" : " ") + lastInterim
                lastInterim = ""
                logInfo("AnthropicTranscriber: endpoint received (\(accumulated.count) chars)")
            }
            endpointRevision &+= 1

        case "TranscriptError":
            failSession("transcript error: \(describeServerError(msg))")

        case "error":
            failSession("server error: \(describeServerError(msg))")

        default:
            break
        }
    }

    // MARK: - Keepalive

    private func startKeepalive() {
        keepaliveTimer?.invalidate()
        keepaliveTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let ws = self.webSocketTask else { return }
                guard self.sessionFailure == nil else { return }
                ws.send(.string("{\"type\":\"KeepAlive\"}")) { error in
                    guard let error else { return }
                    Task { @MainActor [weak self] in
                        guard let self, self.webSocketTask === ws else { return }
                        self.failSession("keepalive failed: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    // MARK: - Failure handling

    /// First failure wins. This keeps a disconnected socket from producing one
    /// log entry per audio buffer and gives finalization an immediate exit path.
    private func failSession(_ reason: String) {
        guard sessionFailure == nil, !finalized else { return }
        sessionFailure = reason
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
        logError("AnthropicTranscriber: \(reason)")
    }

    /// Anthropic errors have appeared both as top-level fields and nested error
    /// objects. Extract useful diagnostics without logging the request or token.
    private func describeServerError(_ message: [String: Any]) -> String {
        let fields = ["message", "description", "error_code", "code", "type"]
        for field in fields {
            if let value = message[field] as? String, !value.isEmpty, value != "error" {
                return value
            }
        }

        if let nested = message["error"] as? [String: Any] {
            for field in fields {
                if let value = nested[field] as? String, !value.isEmpty, value != "error" {
                    return value
                }
            }
            return "unrecognized nested error (keys: \(nested.keys.sorted().joined(separator: ", ")))"
        }

        if let nested = message["error"] as? String, !nested.isEmpty {
            return nested
        }

        return "unrecognized response (keys: \(message.keys.sorted().joined(separator: ", ")))"
    }

    // MARK: - Cleanup

    private func cleanup() {
        generation &+= 1
        keepaliveTimer?.invalidate()
        keepaliveTimer = nil
        receiveTask?.cancel()
        receiveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        webSocketSession?.invalidateAndCancel()
        webSocketSession = nil
        converter = nil
        targetFormat = nil
        finalized = true
        finalizing = false
    }
}
