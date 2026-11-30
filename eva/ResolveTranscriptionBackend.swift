//
//  ResolveTranscriptionBackend.swift
//  eva
//
//  PURPOSE: Choose an executable backend from user intent and credential availability.
//  PURE: Yes.
//  IN: Requested backend and credential presence.
//  OUT: Selected backend plus an explicit fallback diagnostic.
//  INVARIANTS: Missing cloud credentials always fall back to Local; never silently.
//

func resolveTranscriptionBackend(
    requested: TranscriptionBackend,
    hasAnthropicCredential: Bool,
    hasGeminiCredential: Bool,
    hasCodexCredential: Bool = false
) -> GeminiBackendResolution {
    switch requested {
    case .local:
        return GeminiBackendResolution(selected: .local, diagnostic: nil)
    case .anthropic where hasAnthropicCredential:
        return GeminiBackendResolution(selected: .anthropic, diagnostic: nil)
    case .gemini where hasGeminiCredential:
        return GeminiBackendResolution(selected: .gemini, diagnostic: nil)
    case .codex where hasCodexCredential:
        return GeminiBackendResolution(selected: .codex, diagnostic: nil)
    case .codex:
        return GeminiBackendResolution(
            selected: .local,
            diagnostic: "Codex sign-in unavailable; using local SpeechAnalyzer"
        )
    case .anthropic:
        return GeminiBackendResolution(
            selected: .local,
            diagnostic: "Anthropic credential unavailable; using local SpeechAnalyzer"
        )
    case .gemini:
        return GeminiBackendResolution(
            selected: .local,
            diagnostic: "Gemini credential unavailable; using local SpeechAnalyzer"
        )
    }
}
