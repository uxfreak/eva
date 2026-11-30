//
//  GeminiLiveTranscriber.swift
//  eva
//
//  PURPOSE: Own one Gemini Live push-to-talk WebSocket session.
//  DOES NOT OWN: Microphone capture, provider selection, paste behavior, or file fallback.
//  INPUTS: Explicit input format, transcript mode, and streamed buffers.
//  OUTPUTS: One authoritative finalized transcript or typed failure.
//  INVARIANTS: Setup precedes activityStart; audio precedes activityEnd; interim text is never returned.
//

@preconcurrency import AVFoundation
import Foundation

@MainActor
final class GeminiLiveTranscriber {
    static let shared = GeminiLiveTranscriber()

    typealias CredentialProvider = @MainActor () -> GeminiCredential?

    let credentialProvider: CredentialProvider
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
    var finalTranscript = ""
    var audioChunkCount = 0

    init(
        credentialProvider: @escaping CredentialProvider = {
            GeminiTranscriber.shared.credential
        }
    ) {
        self.credentialProvider = credentialProvider
    }
}
