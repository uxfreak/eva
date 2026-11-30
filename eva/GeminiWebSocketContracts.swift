//
//  GeminiWebSocketContracts.swift
//  eva
//
//  PURPOSE: Define the pure RFC 6455 handshake and frame values shared by transport leaves.
//  DOES NOT OWN: Sockets, TLS, Gemini messages, authentication storage, or logging.
//

import Foundation

enum GeminiWebSocketOpcode: UInt8, Sendable {
    case continuation = 0x0
    case text = 0x1
    case binary = 0x2
    case close = 0x8
    case ping = 0x9
    case pong = 0xA
}

struct GeminiWebSocketHandshake: Equatable, Sendable {
    let request: Data
    let expectedAccept: String
}

struct GeminiWebSocketFrame: Equatable, Sendable {
    let isFinal: Bool
    let opcode: GeminiWebSocketOpcode
    let payload: Data
    let consumedBytes: Int
}
