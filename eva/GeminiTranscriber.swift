//
//  GeminiTranscriber.swift
//  eva
//
//  PURPOSE: Own cached Gemini credential state and orchestrate one prerecorded transcription.
//  DOES NOT OWN: Recording, provider selection, paste behavior, or UI policy.
//  INPUTS: A completed local audio file and explicit Regular or Smart mode.
//  OUTPUTS: Non-empty transcript text or GeminiTranscriptionError.
//  INVARIANTS: Credential loads once unless explicitly refreshed; remote audio is always cleanup-attempted.
//  EFFECTS: Environment reads and HTTPS via URLSession.
//

import Combine
import Foundation

@MainActor
final class GeminiTranscriber: ObservableObject {
    static let shared = GeminiTranscriber()

    @Published var hasCredential = false
    @Published var statusText = "Not configured"

    var credential: GeminiCredential?
    var credentialRefreshGeneration = 0
    let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        configuration.waitsForConnectivity = true
        session = URLSession(configuration: configuration)
        refreshCredential()
    }
}
