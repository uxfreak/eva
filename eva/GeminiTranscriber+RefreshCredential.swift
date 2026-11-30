//
//  GeminiTranscriber+RefreshCredential.swift
//  eva
//
//  PURPOSE: Explicitly refresh cached Gemini credential state without authentication UI.
//  PURE: No. Reads the inherited environment synchronously, then the live launchd login
//  environment (`launchctl getenv`) off the main actor.
//  IN: Current process/login credential state.
//  OUT: Published readiness state.
//  INVARIANTS: Never touches Keychain; never logs the key; only the newest refresh may publish.
//

import Foundation

extension GeminiTranscriber {
    func refreshCredential() {
        // Immediate answer from the launch-time environment so callers see state at once.
        applyCredential(try? loadGeminiCredential())

        // ProcessInfo's environment is frozen at launch; launchd holds the current value.
        credentialRefreshGeneration += 1
        let generation = credentialRefreshGeneration
        Task.detached(priority: .userInitiated) {
            let current = try? loadCurrentGeminiCredential()
            await MainActor.run {
                guard generation == GeminiTranscriber.shared.credentialRefreshGeneration else { return }
                GeminiTranscriber.shared.applyCredential(current)
            }
        }
    }

    private func applyCredential(_ loaded: GeminiCredential?) {
        let changed = loaded?.value != credential?.value
        credential = loaded
        hasCredential = loaded != nil
        statusText = loaded != nil ? "Ready" : "No API key"
        guard changed else { return }
        if loaded != nil {
            logInfo("Gemini credential loaded without interaction")
        } else {
            logWarning("Gemini credential unavailable without interaction")
        }
    }
}
