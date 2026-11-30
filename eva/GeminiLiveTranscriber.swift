//
//  GeminiLiveTranscriber.swift
//  eva
//
//  PURPOSE: Own one Gemini Live push-to-talk WebSocket session.
//  DOES NOT OWN: Microphone capture, provider selection, paste behavior, or file fallback.
//  INPUTS: Explicit input format, transcript mode, and streamed buffers.
//  OUTPUTS: One authoritative finalized transcript or typed failure.
//  INVARIANTS: prepare() (token, socket, setup) precedes begin() (activityStart); audio precedes activityEnd; interim text is never returned.
//

@preconcurrency import AVFoundation
import Foundation

@MainActor
final class GeminiLiveTranscriber {

    typealias CredentialProvider = @MainActor () -> GeminiCredential?

    typealias TokenProvider = @MainActor (GeminiCredential) async throws -> GeminiLiveEphemeralToken

    let credentialProvider: CredentialProvider
    let tokenProvider: TokenProvider
    var state: GeminiLiveSessionState = .idle
    var webSocket: GeminiLiveWebSocket?
    var receiveTask: Task<Void, Never>?
    var setupTimeoutTask: Task<Void, Never>?
    var finalTimeoutTask: Task<Void, Never>?
    var audioEncoder: GeminiLiveAudioEncoder?
    var setupOutcome: Result<Void, GeminiLiveTranscriptionError>?
    var finalOutcome: Result<String, GeminiLiveTranscriptionError>?
    var setupContinuation: CheckedContinuation<Void, any Error>?
    var finalContinuation: CheckedContinuation<String, any Error>?
    var lastInterimTranscript = ""
    var liveInterimText = ""
    var finalTranscript = ""
    var audioChunkCount = 0
    /// 16 kHz mono Int16 bytes sent this turn (32,000 per second of audio).
    var audioBytesSent = 0
    /// Mode the session was set up for; begin() never changes it.
    var preparedMode: GeminiTranscriptionMode?
    var preparedLanguage = ""
    /// Interim words as they arrive (for the readout); never the result.
    var onInterim: ((String) -> Void)?

    init(
        credentialProvider: @escaping CredentialProvider = {
            GeminiTranscriber.shared.credential
        },
        tokenProvider: @escaping TokenProvider = { credential in
            try await GeminiLiveTokenStore.shared.take(credential: credential)
        }
    ) {
        self.credentialProvider = credentialProvider
        self.tokenProvider = tokenProvider
    }
}
