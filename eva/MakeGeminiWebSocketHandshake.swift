//
//  MakeGeminiWebSocketHandshake.swift
//  eva
//
//  PURPOSE: Build one authenticated RFC 6455 client upgrade request and expected server proof.
//  PURE: Yes, except caller-provided random bytes.
//  IN: A wss URL and exactly 16 random bytes.
//  OUT: HTTP/1.1 request bytes plus the expected Sec-WebSocket-Accept value.
//  INVARIANTS: Secrets appear only in request bytes; callers must never log the request.
//

import CryptoKit
import Foundation

func makeGeminiWebSocketHandshake(
    url: URL,
    nonce: Data
) throws -> GeminiWebSocketHandshake {
    guard url.scheme == "wss",
          let host = url.host,
          nonce.count == 16 else {
        throw GeminiLiveTranscriptionError.invalidCommand
    }

    let key = nonce.base64EncodedString()
    let path = url.path.isEmpty ? "/" : url.path
    let target = url.query.map { "\(path)?\($0)" } ?? path
    let request = [
        "GET \(target) HTTP/1.1",
        "Host: \(host)",
        "Upgrade: websocket",
        "Connection: Upgrade",
        "Sec-WebSocket-Key: \(key)",
        "Sec-WebSocket-Version: 13",
        "User-Agent: eva-macos/1.0",
        "",
        "",
    ].joined(separator: "\r\n")

    let proofSource = Data("\(key)258EAFA5-E914-47DA-95CA-C5AB0DC85B11".utf8)
    let expectedAccept = Data(Insecure.SHA1.hash(data: proofSource)).base64EncodedString()
    return GeminiWebSocketHandshake(
        request: Data(request.utf8),
        expectedAccept: expectedAccept
    )
}
