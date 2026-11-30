//
//  LoadTranscriptionBackend.swift
//  eva
//
//  PURPOSE: Resolve the persisted provider while preserving the legacy Anthropic toggle.
//  PURE: No. Reads UserDefaults supplied by the caller.
//  IN: UserDefaults store.
//  OUT: One valid TranscriptionBackend.
//  INVARIANTS: Unknown values fall back deterministically; legacy users retain their selection.
//

import Foundation

func loadTranscriptionBackend(defaults: UserDefaults = .standard) -> TranscriptionBackend {
    if let rawValue = defaults.string(forKey: TranscriptionBackend.storageKey),
       let backend = TranscriptionBackend(rawValue: rawValue) {
        return backend
    }

    if defaults.bool(forKey: TranscriptionBackend.legacyAnthropicEnabledKey) {
        return .anthropic
    }

    return .local
}
