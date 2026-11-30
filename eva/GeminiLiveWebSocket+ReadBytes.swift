//
//  GeminiLiveWebSocket+ReadBytes.swift
//  eva
//
//  PURPOSE: Read the next non-empty TLS stream segment from Network.framework.
//  PURE: No. Reads network bytes.
//  IN: An active TLS connection.
//  OUT: Up to 64 KiB or a typed closed/transport failure.
//

@preconcurrency import Network
import Foundation

extension GeminiLiveWebSocket {
    func readBytes() async throws -> Data {
        guard let connection else {
            throw GeminiLiveTranscriptionError.connectionFailed("WebSocket is not connected")
        }

        return try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
                content,
                _,
                isComplete,
                error in
                if let error {
                    continuation.resume(
                        throwing: GeminiLiveTranscriptionError.connectionFailed(error.localizedDescription)
                    )
                } else if let content, !content.isEmpty {
                    continuation.resume(returning: content)
                } else if isComplete {
                    continuation.resume(
                        throwing: GeminiLiveTranscriptionError.connectionFailed("WebSocket closed")
                    )
                } else {
                    continuation.resume(
                        throwing: GeminiLiveTranscriptionError.invalidServerMessage
                    )
                }
            }
        }
    }
}
