//
//  GeminiLiveTranscriber+State.swift
//  eva
//
//  PURPOSE: Centralize explicit Live session transitions, completion, failure, and cleanup.
//  PURE: No. Mutates actor-owned session state and resolves continuations.
//  IN: Typed server events and timeout/failure signals.
//  OUT: Awaitable setup/final outcomes and deterministic cleanup.
//

import Foundation

extension GeminiLiveTranscriber {
    func apply(_ event: GeminiLiveServerEvent) {
        switch event {
        case .setupComplete:
            guard state == .connecting, setupOutcome == nil else { return }
            setupTimeoutTask?.cancel()
            setupTimeoutTask = nil
            setupOutcome = .success(())
            setupContinuation?.resume()
            setupContinuation = nil
            logInfo("GeminiLiveTranscriber: setup acknowledged")

        case .interimTranscript(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                lastInterimTranscript = trimmed
                // Interim events may repeat the whole text or carry the next words only.
                if trimmed.hasPrefix(liveInterimText) || liveInterimText.isEmpty {
                    liveInterimText = trimmed
                } else if !liveInterimText.hasSuffix(trimmed) {
                    liveInterimText += " " + trimmed
                }
                onInterim?(liveInterimText)
            }

        case .finalTranscript(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            finalTranscript = trimmed
            guard state == .finalizing, finalOutcome == nil else { return }
            finalTimeoutTask?.cancel()
            finalTimeoutTask = nil
            finalOutcome = .success(trimmed)
            state = .completed
            finalContinuation?.resume(returning: trimmed)
            finalContinuation = nil
            logInfo("GeminiLiveTranscriber: authoritative final received (\(trimmed.count) chars)")

        case .turnComplete:
            guard state == .finalizing,
                  finalOutcome == nil,
                  !finalTranscript.isEmpty else { return }
            finalTimeoutTask?.cancel()
            finalTimeoutTask = nil
            finalOutcome = .success(finalTranscript)
            state = .completed
            finalContinuation?.resume(returning: finalTranscript)
            finalContinuation = nil

        case .failure(let message):
            failSession(.connectionFailed(message))

        case .ignored:
            break
        }
    }

    func awaitSetup() async throws {
        if let setupOutcome {
            return try setupOutcome.get()
        }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if let setupOutcome {
                    continuation.resume(with: setupOutcome.mapError { $0 as any Error })
                } else {
                    setupContinuation = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.failSession(.cancelled)
            }
        }
    }

    func awaitFinalTranscript() async throws -> String {
        if let finalOutcome {
            return try finalOutcome.get()
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if let finalOutcome {
                    continuation.resume(with: finalOutcome.mapError { $0 as any Error })
                } else {
                    finalContinuation = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.failSession(.cancelled)
            }
        }
    }

    func failSession(_ error: GeminiLiveTranscriptionError) {
        guard state != .failed,
              state != .completed,
              state != .idle else { return }

        state = .failed
        setupTimeoutTask?.cancel()
        setupTimeoutTask = nil
        finalTimeoutTask?.cancel()
        finalTimeoutTask = nil

        if setupOutcome == nil {
            setupOutcome = .failure(error)
            setupContinuation?.resume(throwing: error)
            setupContinuation = nil
        }
        if finalOutcome == nil {
            finalOutcome = .failure(error)
            finalContinuation?.resume(throwing: error)
            finalContinuation = nil
        }

        if error == .cancelled {
            logInfo("GeminiLiveTranscriber: session cancelled")
        } else {
            logError("GeminiLiveTranscriber: \(error.localizedDescription)")
        }
    }

    func cleanupTransport(finalState: GeminiLiveSessionState) {
        setupTimeoutTask?.cancel()
        setupTimeoutTask = nil
        finalTimeoutTask?.cancel()
        finalTimeoutTask = nil
        receiveTask?.cancel()
        receiveTask = nil
        webSocket?.cancel()
        webSocket = nil
        audioEncoder = nil
        state = finalState
    }
}
