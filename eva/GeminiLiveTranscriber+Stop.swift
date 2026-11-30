//
//  GeminiLiveTranscriber+Stop.swift
//  eva
//
//  PURPOSE: End manual VAD and await the authoritative final transcript.
//  PURE: No. Sends activityEnd and awaits server inputTranscription.
//  IN: Active streaming session.
//  OUT: Non-empty finalized transcript.
//

import Foundation

extension GeminiLiveTranscriber {
    func stopStreaming() async throws -> String {
        guard state == .streaming,
              let webSocket else {
            if case .failure(let error) = finalOutcome {
                cleanupTransport(finalState: .failed)
                throw error
            }
            throw GeminiLiveTranscriptionError.cancelled
        }

        state = .finalizing
        // Finalization time grows with turn length; see geminiLiveFinalTimeout.
        let finalTimeout = geminiLiveFinalTimeout(audioSeconds: Double(audioBytesSent) / 32_000)
        finalTimeoutTask = Task { [weak self] in
            do {
                try await Task.sleep(for: finalTimeout)
            } catch {
                return
            }
            self?.failSession(.finalTranscriptTimedOut)
        }

        do {
            // Send the resampler's held-back tail so the last syllable is not
            // trimmed; a flush problem must not cost the whole transcript.
            if let tail = try? audioEncoder?.flush(), !tail.isEmpty {
                try await webSocket.send(text: try encodeGeminiLiveCommand(.audio(tail)))
            }
            let activityEnd = try encodeGeminiLiveCommand(.activityEnd)
            try await webSocket.send(text: activityEnd)
            logInfo("GeminiLiveTranscriber: activityEnd sent after \(audioChunkCount) chunks")

            let text = try await awaitFinalTranscript()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                throw GeminiLiveTranscriptionError.emptyTranscript
            }
            cleanupTransport(finalState: .completed)
            return text
        } catch {
            let liveError = error as? GeminiLiveTranscriptionError
                ?? .connectionFailed(error.localizedDescription)
            failSession(liveError)
            cleanupTransport(finalState: .failed)
            throw liveError
        }
    }
}
