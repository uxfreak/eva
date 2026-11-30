//
//  CreateGeminiTranscription.swift
//  eva
//
//  PURPOSE: Execute one prerecorded Gemini 3.5 Transcribe interaction.
//  PURE: No. Performs an HTTPS request to the Interactions API.
//  IN: Uploaded audio, mode, credential, and URLSession adapter.
//  OUT: A non-empty transcript.
//

import Foundation

func createGeminiTranscription(
    for file: GeminiUploadedFile,
    mode: GeminiTranscriptionMode,
    credential: GeminiCredential,
    session: URLSession
) async throws -> String {
    let request = try makeGeminiInteractionRequest(
        GeminiInteractionInput(credential: credential, file: file, mode: mode)
    )
    let (data, response) = try await session.data(for: request)
    try validateGeminiHTTPResponse(
        data: data,
        response: response,
        operation: "transcription"
    )
    return try parseGeminiInteractionResponse(data)
}
