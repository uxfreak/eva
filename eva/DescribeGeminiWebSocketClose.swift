//
//  DescribeGeminiWebSocketClose.swift
//  eva
//
//  PURPOSE: Turn an RFC 6455 close-frame payload into a diagnosable message and an echo payload.
//  PURE: Yes.
//  IN: The unmasked close payload (optional 2-byte big-endian code, then UTF-8 reason).
//  OUT: The close code (nil when absent), the reason text, and a human-readable description.
//  INVARIANTS: Never throws; malformed or non-UTF-8 reasons degrade to a placeholder; reason is bounded.
//

import Foundation

struct GeminiWebSocketClose: Equatable, Sendable {
    let code: UInt16?
    let reason: String

    /// RFC 6455 §5.5.1: the endpoint echoes the received status code (or an empty body).
    var echoPayload: Data {
        guard let code else { return Data() }
        return Data([UInt8(code >> 8), UInt8(code & 0xFF)])
    }

    var description: String {
        guard let code else { return "WebSocket closed by server (no status code)" }
        guard !reason.isEmpty else { return "WebSocket closed by server (code \(code))" }
        return "WebSocket closed by server (code \(code): \(reason))"
    }
}

nonisolated func describeGeminiWebSocketClose(payload: Data) -> GeminiWebSocketClose {
    let bytes = [UInt8](payload)
    guard bytes.count >= 2 else {
        return GeminiWebSocketClose(code: nil, reason: "")
    }
    let code = UInt16(bytes[0]) << 8 | UInt16(bytes[1])
    let reasonBytes = Data(bytes[2...])
    let reason: String
    if reasonBytes.isEmpty {
        reason = ""
    } else if let text = String(data: reasonBytes, encoding: .utf8) {
        reason = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    } else {
        reason = "<invalid UTF-8 reason>"
    }
    return GeminiWebSocketClose(code: code, reason: reason)
}
