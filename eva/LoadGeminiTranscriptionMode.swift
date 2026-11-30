//
//  LoadGeminiTranscriptionMode.swift
//  eva
//
//  PURPOSE: Load the persisted Gemini mode with regular/verbatim as the safe default.
//  PURE: No. Reads UserDefaults supplied by the caller.
//  IN: UserDefaults store.
//  OUT: A valid GeminiTranscriptionMode.
//

import Foundation

func loadGeminiTranscriptionMode(defaults: UserDefaults = .standard) -> GeminiTranscriptionMode {
    guard let rawValue = defaults.string(forKey: GeminiTranscriptionMode.storageKey),
          let mode = GeminiTranscriptionMode(rawValue: rawValue) else {
        return .regular
    }
    return mode
}
