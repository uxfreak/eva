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

/// `newSessionWindow`: how long the token may be used to open a session
/// (the API default is one minute). The token stays single-use.
func makeGeminiLiveTokenRequest(
    credential: GeminiCredential,
    newSessionWindow: Duration? = nil,
    now: Date = Date()
) throws -> URLRequest {
    guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/auth_tokens") else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue(credential.value, forHTTPHeaderField: "x-goog-api-key")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    var body: [String: Any] = ["uses": 1]
    if let newSessionWindow {
        let formatter = ISO8601DateFormatter()
        let window = Double(newSessionWindow.components.seconds)
        body["newSessionExpireTime"] = formatter.string(from: now.addingTimeInterval(window))
        // The token itself must outlive the window plus a long dictation.
        body["expireTime"] = formatter.string(from: now.addingTimeInterval(window + 30 * 60))
    }
    request.httpBody = try JSONSerialization.data(withJSONObject: body)
    return request
}
