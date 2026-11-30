//
//  GeminiLiveWebSocket+Receive.swift
//  eva
//
//  PURPOSE: Receive one complete WebSocket message as raw data.
//  PURE: No. Reads network bytes.
//  IN: The ready native transport.
//  OUT: One text or binary payload; control frames remain transport concerns.
//  INVARIANTS: Close frames are echoed and surface their code/reason; interleaved data frames are protocol errors.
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
                    // RFC 6455 §5.4: a new data frame may not interleave an unfinished message.
                    guard fragmentedOpcode == nil else {
                        throw GeminiLiveTranscriptionError.connectionFailed(
                            "WebSocket protocol error: data frame arrived inside a fragmented message"
                        )
                    }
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
                    let close = describeGeminiWebSocketClose(payload: frame.payload)
                    // Best-effort echo; the caller tears the transport down either way.
                    var generator = SystemRandomNumberGenerator()
                    let mask = Data((0..<4).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
                    if let echo = try? encodeGeminiWebSocketFrame(
                        opcode: .close,
                        payload: close.echoPayload,
                        mask: mask
                    ) {
                        try? await sendBytes(echo)
                    }
                    throw GeminiLiveTranscriptionError.connectionFailed(close.description)
                }
            }
            inboundBuffer.append(try await readBytes())
        }
    }
}
