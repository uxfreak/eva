//
//  GeminiTranscriber+Transcribe.swift
//  eva
//
//  PURPOSE: Orchestrate upload -> transcription -> best-effort remote deletion.
//  PURE: No. Executes filesystem and HTTPS adapters.
//  IN: Completed audio file and explicit Gemini mode.
//  OUT: Non-empty transcript or typed error.
//  INVARIANTS: Every successful upload receives a deletion attempt on success or failure.
//

import Foundation

extension GeminiTranscriber {
    func transcribe(
        audioURL: URL,
        mode: GeminiTranscriptionMode
    ) async throws -> String {
        guard let credential else {
            throw GeminiTranscriptionError.credentialUnavailable
        }

        var uploadedFile: GeminiUploadedFile?
        do {
            let file = try await uploadGeminiAudioFile(
                at: audioURL,
                credential: credential,
                session: session
            )
            uploadedFile = file

            let transcript = try await createGeminiTranscription(
                for: file,
                mode: mode,
                credential: credential,
                session: session
            )

            do {
                try await deleteGeminiUploadedFile(
                    file,
                    credential: credential,
                    session: session
                )
            } catch {
                logWarning("Gemini remote audio cleanup failed: \(error.localizedDescription)")
            }
            return transcript
        } catch {
            if let uploadedFile {
                do {
                    try await deleteGeminiUploadedFile(
                        uploadedFile,
                        credential: credential,
                        session: session
                    )
                } catch {
                    logWarning("Gemini remote audio cleanup after failure did not complete")
                }
            }
            throw error
        }
    }
}
