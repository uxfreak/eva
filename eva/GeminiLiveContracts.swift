//
//  GeminiLiveContracts.swift
//  eva
//
//  PURPOSE: Define typed commands, events, state, and errors at the Gemini Live boundary.
//  DOES NOT OWN: WebSocket IO, PCM conversion, UI, or recording.
//  INVARIANTS: Final text is authoritative; interim text is never pasted.
//

import Foundation

struct GeminiLiveEphemeralToken: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    let value: String

    var description: String { "GeminiLiveEphemeralToken(redacted)" }
    var debugDescription: String { description }
}

struct GeminiLiveTokenResponse: Decodable, Sendable {
    let name: String
}

enum GeminiLiveClientCommand: Sendable {
    case setup(mode: GeminiTranscriptionMode, languageCodes: [String] = [])
    case activityStart
    case audio(Data)
    case activityEnd
}

enum GeminiLiveServerEvent: Equatable, Sendable {
    case setupComplete
    case interimTranscript(String)
    case finalTranscript(String)
    case turnComplete
    case ignored
    case failure(String)
}

enum GeminiLiveSessionState: String, Sendable {
    case idle
    case connecting
    /// Setup acknowledged; no turn started and no audio sent (standby).
    case ready
    case streaming
    case finalizing
    case completed
    case failed
}

enum GeminiLiveTranscriptionError: LocalizedError, Equatable, Sendable {
    case credentialUnavailable
    case invalidInputFormat
    case invalidCommand
    case invalidServerMessage
    case connectionFailed(String)
    case setupTimedOut
    case finalTranscriptTimedOut
    case emptyTranscript
    case cancelled

    var errorDescription: String? {
        switch self {
        case .credentialUnavailable:
            return "Gemini API key is not configured."
        case .invalidInputFormat:
            return "The microphone format cannot be converted for Gemini Live."
        case .invalidCommand:
            return "Eva could not encode a Gemini Live command."
        case .invalidServerMessage:
            return "Gemini Live returned an invalid server message."
        case .connectionFailed(let message):
            return "Gemini Live connection failed: \(message)"
        case .setupTimedOut:
            return "Gemini Live setup timed out."
        case .finalTranscriptTimedOut:
            return "Gemini Live final transcription timed out."
        case .emptyTranscript:
            return "Gemini Live returned an empty transcription."
        case .cancelled:
            return "Gemini Live transcription was cancelled."
        }
    }
}
