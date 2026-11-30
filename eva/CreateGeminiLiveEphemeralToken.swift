//
//  CreateGeminiLiveEphemeralToken.swift
//  eva
//
//  PURPOSE: Provision a one-use short-lived credential immediately before a Live connection.
//  PURE: No. Performs one HTTPS request.
//  IN: Long-lived credential and ephemeral URLSession adapter.
//  OUT: Redacted ephemeral token valid for one Live session.
//

import Foundation

func createGeminiLiveEphemeralToken(
    credential: GeminiCredential,
    session: URLSession,
    newSessionWindow: Duration? = nil
) async throws -> GeminiLiveEphemeralToken {
    do {
        let request = try makeGeminiLiveTokenRequest(
            credential: credential,
            newSessionWindow: newSessionWindow
        )
        let (data, response) = try await session.data(for: request)
        try validateGeminiHTTPResponse(
            data: data,
            response: response,
            operation: "Live token provisioning"
        )
        return try parseGeminiLiveTokenResponse(data)
    } catch let error as GeminiLiveTranscriptionError {
        throw error
    } catch {
        throw GeminiLiveTranscriptionError.connectionFailed(error.localizedDescription)
    }
}
