//
//  GeminiLiveWebSocket+Cancel.swift
//  eva
//
//  PURPOSE: End the native WebSocket and release its callbacks.
//  PURE: No. Cancels network work.
//  IN: An optional active connection.
//  OUT: Idempotent local teardown.
//

@preconcurrency import Network
import Foundation

extension GeminiLiveWebSocket {
    func cancel() {
        connection?.cancel()
        connection = nil
        inboundBuffer = Data()
        fragmentedPayload = Data()
        fragmentedOpcode = nil
    }
}
