//
//  GeminiTranscriber+RefreshCredential.swift
//  eva
//
//  PURPOSE: Explicitly refresh cached Gemini credential state without authentication UI.
//  PURE: No. Reads the inherited login environment through loadGeminiCredential().
//  IN: Current process/login credential state.
//  OUT: Published readiness state.
//

extension GeminiTranscriber {
    func refreshCredential() {
        do {
            credential = try loadGeminiCredential()
            hasCredential = true
            statusText = "Ready"
            logInfo("Gemini credential loaded without interaction")
        } catch {
            credential = nil
            hasCredential = false
            statusText = "No API key"
            logWarning("Gemini credential unavailable without interaction")
        }
    }
}
