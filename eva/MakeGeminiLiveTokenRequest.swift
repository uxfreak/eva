//
//  MakeGeminiLiveTokenRequest.swift
//  eva
//
//  PURPOSE: Build a one-use ephemeral Live token provisioning request.
//  PURE: Yes.
//  IN: Long-lived Gemini credential.
//  OUT: Auth Tokens API URLRequest.
//  INVARIANTS: The long-lived key appears only in the request header, never the URL or body.
//

import Foundation

func makeGeminiLiveTokenRequest(
    credential: GeminiCredential
) throws -> URLRequest {
    guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/auth_tokens") else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue(credential.value, forHTTPHeaderField: "x-goog-api-key")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: ["uses": 1])
    return request
}
