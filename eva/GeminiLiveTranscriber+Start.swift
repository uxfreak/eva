//
//  GeminiLiveTranscriber+Start.swift
//  eva
//
//  PURPOSE: Establish, configure, and begin one manual-VAD Gemini Live turn.
//  PURE: No. Creates a WebSocket and sends setup/activity commands.
//  IN: Explicit Regular/Smart mode, then the hardware audio format.
//  OUT: prepare() returns at setupComplete (state .ready, nothing sent but setup);
//       begin() returns after activityStart (state .streaming).
//  INVARIANTS: The 6 s setup timer fails the session and cancels the socket, so connect() returns.
//              A prepared session can wait as standby; the server drops it when idle too long.
//

@preconcurrency import AVFoundation
import Foundation

extension GeminiLiveTranscriber {
    func startStreaming(
        inputFormat: AVAudioFormat,
        mode: GeminiTranscriptionMode,
        languageCode: String = ""
    ) async throws {
        try await prepare(mode: mode, languageCode: languageCode)
        try Task.checkCancellation()
        try await begin(inputFormat: inputFormat)
    }

    /// Token, socket and setup; leaves the session open and silent in `.ready`.
    func prepare(mode: GeminiTranscriptionMode, languageCode: String = "") async throws {
        if state != .idle {
            cancel()
        }
        guard let credential = credentialProvider() else {
            throw GeminiLiveTranscriptionError.credentialUnavailable
        }

        setupOutcome = nil
        finalOutcome = nil
        setupContinuation = nil
        finalContinuation = nil
        preparedMode = mode
        state = .connecting

        let webSocket: GeminiLiveWebSocket
        do {
            let token = try await tokenProvider(credential)
            try Task.checkCancellation()
            guard state == .connecting else { throw GeminiLiveTranscriptionError.cancelled }
            let request = try makeGeminiLiveWebSocketRequest(token: token)
            guard let url = request.url else {
                throw GeminiLiveTranscriptionError.invalidCommand
            }
            webSocket = GeminiLiveWebSocket(url: url)
        } catch {
            let liveError = error as? GeminiLiveTranscriptionError
                ?? .connectionFailed(error.localizedDescription)
            failSession(liveError)
            cleanupTransport(finalState: .failed)
            throw liveError
        }
        self.webSocket = webSocket

        setupTimeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(6))
            } catch {
                return
            }
            self?.failSession(.setupTimedOut)
            // failSession only resolves awaiting continuations; cancelling the socket is what
            // unblocks a connect() or handshake read still parked inside Network.framework.
            webSocket.cancel()
        }

        do {
            try await webSocket.connect()
            receiveTask = Task { [weak self] in
                await self?.receiveMessages(from: webSocket)
            }
            let setup = try encodeGeminiLiveCommand(.setup(mode: mode, languageCodes: languageCode.isEmpty ? [] : [languageCode]))
            preparedLanguage = languageCode
            try await webSocket.send(text: setup)
            try await awaitSetup()
            try Task.checkCancellation()
            guard state == .connecting else { throw GeminiLiveTranscriptionError.cancelled }
            state = .ready
        } catch {
            let liveError = error as? GeminiLiveTranscriptionError
                ?? .connectionFailed(error.localizedDescription)
            failSession(liveError)
            cleanupTransport(finalState: .failed)
            throw liveError
        }
    }

    /// Start the turn on a `.ready` session; audio may be fed afterwards.
    func begin(inputFormat: AVAudioFormat) async throws {
        guard state == .ready, let webSocket, let mode = preparedMode else {
            if case .failure(let error) = setupOutcome { throw error }
            throw GeminiLiveTranscriptionError.cancelled
        }
        lastInterimTranscript = ""
        liveInterimText = ""
        finalTranscript = ""
        audioChunkCount = 0
        audioBytesSent = 0
        do {
            audioEncoder = try GeminiLiveAudioEncoder(inputFormat: inputFormat)
            let activityStart = try encodeGeminiLiveCommand(.activityStart)
            try await webSocket.send(text: activityStart)
            guard state == .ready else { throw GeminiLiveTranscriptionError.cancelled }
            state = .streaming
            logInfo("GeminiLiveTranscriber: streaming started (\(mode.title), manual VAD)")
        } catch {
            let liveError = error as? GeminiLiveTranscriptionError
                ?? .connectionFailed(error.localizedDescription)
            failSession(liveError)
            cleanupTransport(finalState: .failed)
            throw liveError
        }
    }
}
