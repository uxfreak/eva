//
//  SaveTranscriptionBackend.swift
//  eva
//
//  PURPOSE: Persist one provider selection and keep the legacy Anthropic flag coherent.
//  PURE: No. Writes UserDefaults supplied by the caller.
//  IN: Backend and UserDefaults store.
//  OUT: None.
//  INVARIANTS: Gemini, Anthropic, and Local cannot be enabled simultaneously.
//

import Foundation

func saveTranscriptionBackend(
    _ backend: TranscriptionBackend,
    defaults: UserDefaults = .standard
) {
    defaults.set(backend.rawValue, forKey: TranscriptionBackend.storageKey)
    defaults.set(backend == .anthropic, forKey: TranscriptionBackend.legacyAnthropicEnabledKey)
}
