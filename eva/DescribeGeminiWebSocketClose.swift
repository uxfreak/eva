//
//  DescribeGeminiWebSocketClose.swift
//  eva
//
//  PURPOSE: Turn a WebSocket close code and reason into a diagnosable message.
//  PURE: Yes.
//  IN: Close code (URLSessionWebSocketTask.CloseCode raw value; 0 = none) and
//  optional UTF-8 reason bytes.
//  OUT: Code, sanitized reason (at most 200 characters) and a description.
//

import Foundation

nonisolated struct GeminiWebSocketClose: Equatable, Sendable {
    let code: Int?
    let reason: String

    var description: String {
        guard let code else { return "WebSocket closed by server (no status code)" }
        guard !reason.isEmpty else { return "WebSocket closed by server (code \(code))" }
        return "WebSocket closed by server (code \(code): \(reason))"
    }
}

nonisolated func describeGeminiWebSocketClose(code: Int, reason: Data?) -> GeminiWebSocketClose {
    let reasonText: String
    if let reason, !reason.isEmpty {
        if let text = String(data: reason, encoding: .utf8) {
            reasonText = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        } else {
            reasonText = "<invalid UTF-8 reason>"
        }
    } else {
        reasonText = ""
    }
    return GeminiWebSocketClose(code: code == 0 ? nil : code, reason: reasonText)
}
