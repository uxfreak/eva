//
//  LoadGeminiCredential.swift
//  eva
//
//  PURPOSE: Load Gemini credentials without invoking any authentication service or UI.
//  PURE: No. Reads the process environment.
//  IN: GEMINI_API_KEY inherited from the persistent macOS login environment.
//  OUT: A non-empty credential and its source.
//  INVARIANTS: Never touches Keychain, displays a password prompt, logs, or returns an empty key.
//

import Foundation

func loadGeminiCredential() throws -> GeminiCredential {
    if let environmentValue = ProcessInfo.processInfo.environment["GEMINI_API_KEY"]?
        .trimmingCharacters(in: .whitespacesAndNewlines),
       !environmentValue.isEmpty {
        return GeminiCredential(value: environmentValue, source: .environment)
    }

    throw GeminiTranscriptionError.credentialUnavailable
}
