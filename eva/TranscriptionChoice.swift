//
//  TranscriptionChoice.swift
//  eva
//
//  PURPOSE: The settings' single, jargon-free transcription choice (spec §5.2) and the language
//           setting (§6.5). Each choice maps onto the existing backend + transport keys.
//

import Foundation

enum TranscriptionChoice: String, CaseIterable, Identifiable {
    case geminiFast
    case geminiRecorded
    case onDevice
    case claude
    case codex

    var id: String { rawValue }

    var title: String {
        switch self {
        case .geminiFast: "Gemini, fast"
        case .geminiRecorded: "Gemini, after you let go"
        case .onDevice: "On this Mac"
        case .claude: "Claude"
        case .codex: "Codex"
        }
    }

    var note: String {
        switch self {
        case .geminiFast: "Streams while you speak. Text in under a second."
        case .geminiRecorded: "Uploads the recording when you release. Steadier on weak networks."
        case .onDevice: "Nothing leaves the Mac. Slower, less accurate."
        case .claude: "Uses your Claude Code sign-in."
        case .codex: "Uses your ChatGPT sign-in from Codex. Unofficial; may stop working."
        }
    }

    /// Short route name for readouts: `gemini fast`.
    var readoutName: String {
        switch self {
        case .geminiFast: "gemini fast"
        case .geminiRecorded: "gemini"
        case .onDevice: "on device"
        case .claude: "claude"
        case .codex: "codex"
        }
    }

    static func load(_ defaults: UserDefaults = .standard) -> TranscriptionChoice {
        switch loadTranscriptionBackend(defaults: defaults) {
        case .local: return .onDevice
        case .anthropic: return .claude
        case .codex: return .codex
        case .gemini: return loadGeminiTranscriptionTransport(defaults: defaults) == .live ? .geminiFast : .geminiRecorded
        }
    }

    func save(_ defaults: UserDefaults = .standard) {
        switch self {
        case .geminiFast:
            saveTranscriptionBackend(.gemini, defaults: defaults)
            saveGeminiTranscriptionTransport(.live, defaults: defaults)
        case .geminiRecorded:
            saveTranscriptionBackend(.gemini, defaults: defaults)
            saveGeminiTranscriptionTransport(.recordedFile, defaults: defaults)
        case .onDevice:
            saveTranscriptionBackend(.local, defaults: defaults)
        case .claude:
            saveTranscriptionBackend(.anthropic, defaults: defaults)
        case .codex:
            saveTranscriptionBackend(.codex, defaults: defaults)
        }
    }
}

/// What the user speaks. `auto` lets the provider detect it.
struct TranscriptionLanguage: Hashable, Identifiable {
    let code: String   // BCP-47; empty = auto
    let name: String

    var id: String { code }
    var isAuto: Bool { code.isEmpty }

    static let storageKey = "transcriptionLanguage"
    static let auto = TranscriptionLanguage(code: "", name: "auto")
    static let quick: [TranscriptionLanguage] = [.auto, .init(code: "en", name: "english"), .init(code: "hi", name: "hindi")]
    static let all: [TranscriptionLanguage] = quick + [
        .init(code: "mr", name: "marathi"), .init(code: "ta", name: "tamil"), .init(code: "te", name: "telugu"),
        .init(code: "bn", name: "bengali"), .init(code: "gu", name: "gujarati"), .init(code: "kn", name: "kannada"),
        .init(code: "es", name: "spanish"), .init(code: "fr", name: "french"), .init(code: "de", name: "german"),
        .init(code: "pt", name: "portuguese"), .init(code: "ja", name: "japanese"), .init(code: "zh", name: "chinese"),
    ]

    static func load(_ defaults: UserDefaults = .standard) -> TranscriptionLanguage {
        let code = defaults.string(forKey: storageKey) ?? ""
        return all.first { $0.code == code } ?? .auto
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set(code, forKey: Self.storageKey)
    }
}
