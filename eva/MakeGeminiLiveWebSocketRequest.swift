//
//  MakeGeminiLiveWebSocketRequest.swift
//  eva
//
//  PURPOSE: Build the authenticated Live API WebSocket handshake request.
//  PURE: Yes.
//  IN: One-use ephemeral token.
//  OUT: URLRequest authenticated through the query field required by the raw WebSocket API.
//  INVARIANTS: The long-lived API key never appears in the URL.
//

import Foundation

func makeGeminiLiveWebSocketRequest(
    token: GeminiLiveEphemeralToken
) throws -> URLRequest {
    guard !token.value.isEmpty,
          var components = URLComponents(
            string: "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContentConstrained"
          ) else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }
    components.queryItems = [URLQueryItem(name: "access_token", value: token.value)]
    guard let url = components.url else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }

    var request = URLRequest(url: url)
    request.timeoutInterval = 10
    request.setValue("eva-macos/1.0", forHTTPHeaderField: "User-Agent")
    return request
}
