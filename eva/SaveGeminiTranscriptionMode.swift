//
//  SaveGeminiTranscriptionMode.swift
//  eva
//
//  PURPOSE: Persist the selected Gemini transcription mode.
//  PURE: No. Writes UserDefaults supplied by the caller.
//  IN: Mode and UserDefaults store.
//  OUT: None.
//

import Foundation

func saveGeminiTranscriptionMode(
    _ mode: GeminiTranscriptionMode,
    defaults: UserDefaults = .standard
) {
    defaults.set(mode.rawValue, forKey: GeminiTranscriptionMode.storageKey)
}
