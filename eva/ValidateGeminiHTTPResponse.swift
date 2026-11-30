//
//  ValidateGeminiHTTPResponse.swift
//  eva
//
//  PURPOSE: Centralize HTTP success and error-envelope validation for every Gemini operation.
//  PURE: Yes.
//  IN: Response bytes, URLResponse, and a bounded operation label.
//  OUT: The validated HTTP response.
//  INVARIANTS: Non-2xx responses always become typed, user-safe diagnostics.
//

import Foundation

@discardableResult
func validateGeminiHTTPResponse(
    data: Data,
    response: URLResponse,
    operation: String
) throws -> HTTPURLResponse {
    guard let http = response as? HTTPURLResponse else {
        throw GeminiTranscriptionError.invalidResponse(operation: operation)
    }
    guard (200..<300).contains(http.statusCode) else {
        throw GeminiTranscriptionError.apiFailure(
            operation: operation,
            statusCode: http.statusCode,
            message: parseGeminiAPIError(data, fallback: "Request rejected")
        )
    }
    return http
}
