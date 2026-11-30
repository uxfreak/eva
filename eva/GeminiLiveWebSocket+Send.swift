//
//  GeminiLiveWebSocket+Send.swift
//  eva
//
//  PURPOSE: Send one complete UTF-8 text message on the ready WebSocket.
//  PURE: No. Writes network bytes.
//  IN: A Gemini JSON command string.
//  OUT: Completion after Network.framework accepts or rejects the message.
//

@preconcurrency import Network
import Foundation

extension GeminiLiveWebSocket {
    func send(text: String) async throws {
        var generator = SystemRandomNumberGenerator()
        let mask = Data((0..<4).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        let frame = try encodeGeminiWebSocketFrame(
            opcode: .text,
            payload: Data(text.utf8),
            mask: mask
        )
        try await sendBytes(frame)
    }
}
