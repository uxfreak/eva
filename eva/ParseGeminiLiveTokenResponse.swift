//
//  ParseGeminiLiveTokenResponse.swift
//  eva
//
//  PURPOSE: Validate an Auth Tokens API response without exposing the token in diagnostics.
//  PURE: Yes.
//  IN: Successful response body.
//  OUT: Non-empty redacted ephemeral-token value.
//

import Foundation

func parseGeminiLiveTokenResponse(
    _ data: Data
) throws -> GeminiLiveEphemeralToken {
    guard let response = try? JSONDecoder().decode(GeminiLiveTokenResponse.self, from: data) else {
        throw GeminiLiveTranscriptionError.invalidServerMessage
    }
    let value = response.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else {
        throw GeminiLiveTranscriptionError.invalidServerMessage
    }
    return GeminiLiveEphemeralToken(value: value)
}
