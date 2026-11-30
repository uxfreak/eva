//
//  LoadGeminiTranscriptionTransport.swift
//  eva
//
//  PURPOSE: Load Gemini delivery with live streaming as the latency-first default.
//  PURE: No. Reads UserDefaults supplied by the caller.
//  IN: UserDefaults store.
//  OUT: One valid GeminiTranscriptionTransport.
//

import Foundation

func loadGeminiTranscriptionTransport(
    defaults: UserDefaults = .standard
) -> GeminiTranscriptionTransport {
    guard let rawValue = defaults.string(forKey: GeminiTranscriptionTransport.storageKey),
          let transport = GeminiTranscriptionTransport(rawValue: rawValue) else {
        return .live
    }
    return transport
}
