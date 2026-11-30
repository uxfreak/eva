//
//  GeminiTranscriber+Transcribe.swift
//  eva
//
//  PURPOSE: Orchestrate transcode -> upload -> transcription -> best-effort remote deletion.
//  PURE: No. Executes filesystem and HTTPS adapters.
//  IN: Completed audio file and explicit Gemini mode.
//  OUT: Non-empty transcript or typed error.
//  INVARIANTS: Every successful upload receives a deletion attempt on success, failure, or cancellation.
//  Deletion runs detached (never inherits the caller's cancellation, never delays the transcript).
//  The caller's WAV is never modified; only a temporary 16 kHz mono Int16 copy is uploaded.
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

        let transcodedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("eva-gemini-upload-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: transcodedURL) }
        let uploadURL: URL
        do {
            try await transcodeForGeminiUploadOffMain(from: audioURL, to: transcodedURL)
            uploadURL = transcodedURL
        } catch {
            // A larger upload is still better than no Gemini attempt; the deadline bounds it.
            logWarning("Gemini upload transcode failed; uploading original WAV: \(error.localizedDescription)")
            uploadURL = audioURL
        }
        try Task.checkCancellation()

        var uploadedFile: GeminiUploadedFile?
        do {
            let file = try await uploadGeminiAudioFile(
                at: uploadURL,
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
            scheduleGeminiRemoteDeletion(file, credential: credential, session: session, context: "after success")
            return transcript
        } catch {
            if let uploadedFile {
                scheduleGeminiRemoteDeletion(
                    uploadedFile,
                    credential: credential,
                    session: session,
                    context: "after failure"
                )
            }
            throw error
        }
    }
}

/// Transcoding is synchronous file IO; keep it off the main actor.
private func transcodeForGeminiUploadOffMain(from sourceURL: URL, to destinationURL: URL) async throws {
    try await Task.detached(priority: .userInitiated) {
        try transcodeForGeminiUpload(from: sourceURL, to: destinationURL)
    }.value
}

/// Detached so the 5 s deadline's cancellation cannot abort cleanup and the transcript returns first.
/// Logs only the context and the error description, never the credential or file URI.
private func scheduleGeminiRemoteDeletion(
    _ file: GeminiUploadedFile,
    credential: GeminiCredential,
    session: URLSession,
    context: String
) {
    Task.detached(priority: .utility) {
        do {
            try await deleteGeminiUploadedFile(file, credential: credential, session: session)
        } catch {
            await logWarning("Gemini remote audio cleanup \(context) failed: \(error.localizedDescription)")
        }
    }
}
