//
//  TranscribeGeminiBeforeDeadline.swift
//  eva
//
//  PURPOSE: Bound prerecorded Gemini latency without shortening the lifetime of audio it may still read.
//  PURE: No. Copies one sealed WAV, starts Gemini HTTPS work, and races an explicit deadline.
//  INPUTS: Original sealed WAV, frozen Gemini mode, and caller-owned timeout duration.
//  OUTPUTS: Gemini text before the deadline, or a typed timeout/provider/cancellation error.
//  INVARIANTS: The provider owns its copy until it exits; a late completion is never returned after timeout.
//

import Foundation

enum GeminiRecordedDeadlineError: LocalizedError {
    case timedOut

    var errorDescription: String? {
        "Recorded Gemini exceeded Eva's latency budget"
    }
}

private actor FirstGeminiRecordedOutcome {
    private var outcome: Result<String, Error>?
    private var continuation: CheckedContinuation<String, Error>?

    func resolve(_ result: Result<String, Error>) {
        guard outcome == nil else { return }
        outcome = result
        continuation?.resume(with: result)
        continuation = nil
    }

    func value() async throws -> String {
        if let outcome {
            return try outcome.get()
        }
        return try await withCheckedThrowingContinuation { continuation in
            if let outcome {
                continuation.resume(with: outcome)
            } else {
                self.continuation = continuation
            }
        }
    }
}

func transcribeGeminiBeforeDeadline(
    audioURL: URL,
    mode: GeminiTranscriptionMode,
    timeout: Duration
) async throws -> String {
    let providerAudioURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("eva-gemini-attempt-\(UUID().uuidString).wav")
    try FileManager.default.copyItem(at: audioURL, to: providerAudioURL)

    let firstOutcome = FirstGeminiRecordedOutcome()
    let providerTask = Task { @MainActor in
        defer { try? FileManager.default.removeItem(at: providerAudioURL) }
        do {
            let text = try await GeminiTranscriber.shared.transcribe(
                audioURL: providerAudioURL,
                mode: mode
            )
            await firstOutcome.resolve(.success(text))
        } catch {
            await firstOutcome.resolve(.failure(error))
        }
    }
    let deadlineTask = Task {
        do {
            try await Task.sleep(for: timeout)
            await firstOutcome.resolve(.failure(GeminiRecordedDeadlineError.timedOut))
        } catch {
            await firstOutcome.resolve(.failure(CancellationError()))
        }
    }

    return try await withTaskCancellationHandler {
        defer {
            providerTask.cancel()
            deadlineTask.cancel()
        }
        return try await firstOutcome.value()
    } onCancel: {
        providerTask.cancel()
        deadlineTask.cancel()
        Task {
            await firstOutcome.resolve(.failure(CancellationError()))
        }
    }
}
