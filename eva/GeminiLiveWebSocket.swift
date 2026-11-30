//
//  GeminiLiveWebSocket.swift
//  eva
//
//  PURPOSE: Own one RFC 6455 WebSocket connection over native Network.framework TLS.
//  DOES NOT OWN: Authentication, Gemini protocol messages, transcription state, or audio conversion.
//  INPUTS: A fully authenticated wss URL.
//  OUTPUTS: Async connect, text send, binary/text receive, and deterministic cancellation.
//  INVARIANTS: Callers never access NWConnection directly; authentication values are never logged;
//  every client frame is masked and every server upgrade is cryptographically validated.
//

@preconcurrency import Network
import Foundation

final class GeminiLiveWebSocket: @unchecked Sendable {
    typealias DiagnosticHandler = @Sendable (String) -> Void

    let url: URL
    let queue = DispatchQueue(label: "design.faux.eva.gemini-live-websocket")
    let diagnosticHandler: DiagnosticHandler?
    var connection: NWConnection?
    var inboundBuffer = Data()
    var fragmentedPayload = Data()
    var fragmentedOpcode: GeminiWebSocketOpcode?

    init(url: URL, diagnosticHandler: DiagnosticHandler? = nil) {
        self.url = url
        self.diagnosticHandler = diagnosticHandler
    }
}
