//
//  EncodeGeminiWebSocketFrame.swift
//  eva
//
//  PURPOSE: Encode one complete masked RFC 6455 client frame.
//  PURE: Yes.
//  IN: Opcode, payload, and exactly four caller-provided mask bytes.
//  OUT: Wire-ready bytes supporting 7-bit, 16-bit, and 64-bit lengths.
//

import Foundation

func encodeGeminiWebSocketFrame(
    opcode: GeminiWebSocketOpcode,
    payload: Data,
    mask: Data
) throws -> Data {
    guard mask.count == 4 else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }

    var frame = Data([0x80 | opcode.rawValue])
    let count = UInt64(payload.count)
    if count <= 125 {
        frame.append(0x80 | UInt8(count))
    } else if count <= UInt64(UInt16.max) {
        frame.append(0x80 | 126)
        frame.append(UInt8((count >> 8) & 0xFF))
        frame.append(UInt8(count & 0xFF))
    } else {
        frame.append(0x80 | 127)
        for shift in stride(from: 56, through: 0, by: -8) {
            frame.append(UInt8((count >> UInt64(shift)) & 0xFF))
        }
    }

    frame.append(mask)
    let maskBytes = [UInt8](mask)
    frame.append(contentsOf: payload.enumerated().map { index, byte in
        byte ^ maskBytes[index % 4]
    })
    return frame
}
