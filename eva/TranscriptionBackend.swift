//
//  TranscriptionBackend.swift
//  eva
//
//  PURPOSE: Identify the mutually exclusive transcription provider selected by the user.
//  DOES NOT OWN: Credential validation, persistence, recording, or network effects.
//  INVARIANTS: Exactly one backend is selected for each recording session.
//

import Foundation

enum TranscriptionBackend: String, CaseIterable, Identifiable, Sendable {
    case local
    case anthropic
    case gemini
    case codex

    static let storageKey = "transcriptionBackend"
    static let legacyAnthropicEnabledKey = "useAnthropicSTT"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .local: return "Local"
        case .anthropic: return "Anthropic"
        case .gemini: return "Gemini"
        case .codex: return "Codex"
        }
    }
}
