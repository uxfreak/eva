//
//  GeminiLiveWebSocket+Receive.swift
//  eva
//
//  PURPOSE: Receive one complete WebSocket message as raw data.
//  PURE: No. Reads network bytes.
//  IN: The ready native transport.
//  OUT: One text or binary payload; control frames remain transport concerns.
//

@preconcurrency import Network
import Foundation

extension GeminiLiveWebSocket {
    func receive() async throws -> Data {
        while true {
            while let frame = try decodeGeminiWebSocketFrame(from: inboundBuffer) {
                inboundBuffer.removeSubrange(0..<frame.consumedBytes)
                switch frame.opcode {
                case .text, .binary:
                    if frame.isFinal {
                        return frame.payload
                    }
                    fragmentedOpcode = frame.opcode
                    fragmentedPayload = frame.payload
                case .continuation:
                    guard fragmentedOpcode != nil else {
                        throw GeminiLiveTranscriptionError.invalidServerMessage
                    }
                    fragmentedPayload.append(frame.payload)
                    if frame.isFinal {
                        let payload = fragmentedPayload
                        fragmentedPayload = Data()
                        fragmentedOpcode = nil
                        return payload
                    }
                case .ping:
                    var generator = SystemRandomNumberGenerator()
                    let mask = Data((0..<4).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
                    let pong = try encodeGeminiWebSocketFrame(
                        opcode: .pong,
                        payload: frame.payload,
                        mask: mask
                    )
                    try await sendBytes(pong)
                case .pong:
                    continue
                case .close:
                    throw GeminiLiveTranscriptionError.connectionFailed("WebSocket closed")
                }
            }
            inboundBuffer.append(try await readBytes())
        }
    }
}
