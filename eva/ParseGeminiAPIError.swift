//
//  ParseGeminiAPIError.swift
//  eva
//
//  PURPOSE: Convert API error JSON into a bounded diagnostic without exposing credentials.
//  PURE: Yes.
//  IN: Response bytes and fallback HTTP label.
//  OUT: A short user-safe message.
//

import Foundation

func parseGeminiAPIError(_ data: Data, fallback: String) -> String {
    guard let envelope = try? JSONDecoder().decode(GeminiAPIErrorEnvelope.self, from: data),
          let message = envelope.error?.message?.trimmingCharacters(in: .whitespacesAndNewlines),
          !message.isEmpty else {
        return fallback
    }
    return String(message.prefix(500))
}
