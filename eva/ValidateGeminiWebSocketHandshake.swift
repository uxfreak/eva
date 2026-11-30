//
//  ValidateGeminiWebSocketHandshake.swift
//  eva
//
//  PURPOSE: Validate the complete HTTP WebSocket upgrade response without accepting partial proof.
//  PURE: Yes.
//  IN: Header bytes through CRLF-CRLF and the expected accept digest.
//  OUT: Success only for HTTP 101 + Upgrade + Connection + exact Sec-WebSocket-Accept.
//

import Foundation

func validateGeminiWebSocketHandshake(
    headerData: Data,
    expectedAccept: String
) throws {
    guard let text = String(data: headerData, encoding: .utf8) else {
        throw GeminiLiveTranscriptionError.connectionFailed("Invalid WebSocket upgrade response")
    }
    let lines = text.components(separatedBy: "\r\n")
    guard lines.first?.contains(" 101 ") == true else {
        throw GeminiLiveTranscriptionError.connectionFailed("Gemini rejected the WebSocket upgrade")
    }

    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
        guard let separator = line.firstIndex(of: ":") else { continue }
        let name = line[..<separator].trimmingCharacters(in: .whitespaces).lowercased()
        let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
        headers[name] = value
    }

    guard headers["upgrade"]?.lowercased() == "websocket",
          headers["connection"]?.lowercased().contains("upgrade") == true,
          headers["sec-websocket-accept"] == expectedAccept else {
        throw GeminiLiveTranscriptionError.connectionFailed("WebSocket upgrade proof was invalid")
    }
}
