//
//  SaveGeminiTranscriptionTransport.swift
//  eva
//
//  PURPOSE: Persist the selected Gemini delivery transport.
//  PURE: No. Writes UserDefaults supplied by the caller.
//  IN: Transport and UserDefaults store.
//  OUT: None.
//

import Foundation

func saveGeminiTranscriptionTransport(
    _ transport: GeminiTranscriptionTransport,
    defaults: UserDefaults = .standard
) {
    defaults.set(transport.rawValue, forKey: GeminiTranscriptionTransport.storageKey)
}
