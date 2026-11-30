//
//  GeminiLiveTranscriber+Receive.swift
//  eva
//
//  PURPOSE: Receive WebSocket payloads and feed validated events into session state.
//  PURE: No. Reads WebSocket messages.
//  IN: Active native TLS WebSocket transport.
//  OUT: State transitions, transcript completion, or typed failure.
//

import Foundation

extension GeminiLiveTranscriber {
    func receiveMessages(from webSocket: GeminiLiveWebSocket) async {
        while !Task.isCancelled,
              state == .connecting || state == .ready || state == .streaming || state == .finalizing {
            do {
                let data = try await webSocket.receive()
                let event = try parseGeminiLiveServerEvent(data)
                apply(event)
            } catch is CancellationError {
                break
            } catch {
                if state == .connecting || state == .ready || state == .streaming || state == .finalizing {
                    let liveError = error as? GeminiLiveTranscriptionError
                        ?? .connectionFailed(error.localizedDescription)
                    failSession(liveError)
                }
                break
            }
        }
    }
}
