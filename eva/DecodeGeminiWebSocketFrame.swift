//
//  DecodeGeminiWebSocketFrame.swift
//  eva
//
//  PURPOSE: Decode at most one complete RFC 6455 frame from an incremental byte buffer.
//  PURE: Yes.
//  IN: Buffered server bytes, possibly incomplete.
//  OUT: Nil until complete, otherwise a typed frame and exact consumed-byte count.
//  INVARIANTS: Reserved bits/opcodes and payloads above 4 MiB are rejected.
//

import Foundation

func decodeGeminiWebSocketFrame(
    from data: Data
) throws -> GeminiWebSocketFrame? {
    guard data.count >= 2 else { return nil }
    let bytes = [UInt8](data)
    guard bytes[0] & 0x70 == 0,
          let opcode = GeminiWebSocketOpcode(rawValue: bytes[0] & 0x0F) else {
        throw GeminiLiveTranscriptionError.invalidServerMessage
    }

    let isFinal = bytes[0] & 0x80 != 0
    let isMasked = bytes[1] & 0x80 != 0
    var payloadLength = UInt64(bytes[1] & 0x7F)
    var cursor = 2

    if payloadLength == 126 {
        guard data.count >= cursor + 2 else { return nil }
        payloadLength = UInt64(bytes[cursor]) << 8 | UInt64(bytes[cursor + 1])
        cursor += 2
    } else if payloadLength == 127 {
        guard data.count >= cursor + 8 else { return nil }
        payloadLength = 0
        for byte in bytes[cursor..<(cursor + 8)] {
            payloadLength = payloadLength << 8 | UInt64(byte)
        }
        cursor += 8
    }

    guard payloadLength <= 4 * 1_024 * 1_024,
          payloadLength <= UInt64(Int.max) else {
        throw GeminiLiveTranscriptionError.invalidServerMessage
    }

    var maskBytes: [UInt8] = []
    if isMasked {
        guard data.count >= cursor + 4 else { return nil }
        maskBytes = Array(bytes[cursor..<(cursor + 4)])
        cursor += 4
    }

    let payloadCount = Int(payloadLength)
    guard data.count >= cursor + payloadCount else { return nil }
    var payload = Data(bytes[cursor..<(cursor + payloadCount)])
    if isMasked {
        payload = Data(payload.enumerated().map { index, byte in
            byte ^ maskBytes[index % 4]
        })
    }

    return GeminiWebSocketFrame(
        isFinal: isFinal,
        opcode: opcode,
        payload: payload,
        consumedBytes: cursor + payloadCount
    )
}
