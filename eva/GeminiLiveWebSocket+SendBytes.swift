//
//  GeminiLiveWebSocket+SendBytes.swift
//  eva
//
//  PURPOSE: Write one complete TLS stream segment and await transport acceptance.
//  PURE: No. Writes network bytes.
//  IN: Wire-ready handshake or WebSocket frame bytes.
//  OUT: Completion or typed transport failure.
//

@preconcurrency import Network
import Foundation

extension GeminiLiveWebSocket {
    func sendBytes(_ data: Data) async throws {
        guard let connection else {
            throw GeminiLiveTranscriptionError.connectionFailed("WebSocket is not connected")
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(
                content: data,
                completion: .contentProcessed { error in
                    if let error {
                        continuation.resume(
                            throwing: GeminiLiveTranscriptionError.connectionFailed(error.localizedDescription)
                        )
                    } else {
                        continuation.resume()
                    }
                }
            )
        }
    }
}
