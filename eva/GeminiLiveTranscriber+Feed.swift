//
//  GeminiLiveTranscriber+Feed.swift
//  eva
//
//  PURPOSE: Convert and send one ordered microphone buffer to an active Live turn.
//  PURE: No. Advances converter state and performs WebSocket IO.
//  IN: One AVAudioPCMBuffer.
//  OUT: None on success; typed error on conversion or transport failure.
//

@preconcurrency import AVFoundation

extension GeminiLiveTranscriber {
    func feedBuffer(_ buffer: AVAudioPCMBuffer) async throws {
        guard state == .streaming,
              let audioEncoder,
              let webSocket else {
            if case .failure(let error) = finalOutcome {
                throw error
            }
            throw GeminiLiveTranscriptionError.cancelled
        }

        do {
            let pcm = try audioEncoder.encode(buffer)
            guard !pcm.isEmpty else { return }
            let message = try encodeGeminiLiveCommand(.audio(pcm))
            try await webSocket.send(text: message)
            audioChunkCount += 1
            audioBytesSent += pcm.count
        } catch {
            let liveError = error as? GeminiLiveTranscriptionError
                ?? .connectionFailed(error.localizedDescription)
            failSession(liveError)
            throw liveError
        }
    }
}
