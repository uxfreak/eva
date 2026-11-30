//
//  GeminiLiveTranscriber+Start.swift
//  eva
//
//  PURPOSE: Establish, configure, and begin one manual-VAD Gemini Live turn.
//  PURE: No. Creates a WebSocket and sends setup/activity commands.
//  IN: Hardware audio format and explicit Regular/Smart mode.
//  OUT: Returns only after setupComplete and activityStart.
//  INVARIANTS: The 6 s setup timer fails the session and cancels the socket, so connect() returns.
//

@preconcurrency import AVFoundation
import Foundation

extension GeminiLiveTranscriber {
    func startStreaming(
        inputFormat: AVAudioFormat,
        mode: GeminiTranscriptionMode
    ) async throws {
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
        lastInterimTranscript = ""
        finalTranscript = ""
        audioChunkCount = 0
        audioBytesSent = 0
        audioEncoder = try GeminiLiveAudioEncoder(inputFormat: inputFormat)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 600
        let session = URLSession(configuration: configuration)
        let token = try await createGeminiLiveEphemeralToken(
            credential: credential,
            session: session
        )
        session.finishTasksAndInvalidate()
        try Task.checkCancellation()
        let request = try makeGeminiLiveWebSocketRequest(token: token)
        guard let url = request.url else {
            throw GeminiLiveTranscriptionError.invalidCommand
        }
        let webSocket = GeminiLiveWebSocket(url: url)
        self.webSocket = webSocket
        state = .connecting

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
            let setup = try encodeGeminiLiveCommand(.setup(mode: mode))
            try await webSocket.send(text: setup)
            try await awaitSetup()
            try Task.checkCancellation()

            let activityStart = try encodeGeminiLiveCommand(.activityStart)
            try await webSocket.send(text: activityStart)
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
