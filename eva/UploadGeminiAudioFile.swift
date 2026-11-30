//
//  UploadGeminiAudioFile.swift
//  eva
//
//  PURPOSE: Execute the two-step resumable Files API upload.
//  PURE: No. Reads file metadata and performs HTTPS requests.
//  IN: Local WAV URL, credential, and URLSession adapter.
//  OUT: A typed remote audio reference.
//

import Foundation

func uploadGeminiAudioFile(
    at audioURL: URL,
    credential: GeminiCredential,
    session: URLSession
) async throws -> GeminiUploadedFile {
    guard audioURL.isFileURL,
          FileManager.default.fileExists(atPath: audioURL.path),
          let attributes = try? FileManager.default.attributesOfItem(atPath: audioURL.path),
          let size = attributes[.size] as? NSNumber,
          size.int64Value > 0 else {
        throw GeminiTranscriptionError.audioFileUnavailable
    }

    let byteCount = size.int64Value
    let startRequest = try makeGeminiUploadStartRequest(
        GeminiUploadStartInput(
            credential: credential,
            byteCount: byteCount,
            mimeType: "audio/wav",
            displayName: audioURL.lastPathComponent
        )
    )
    let (startData, startResponse) = try await session.data(for: startRequest)
    let startHTTP = try validateGeminiHTTPResponse(
        data: startData,
        response: startResponse,
        operation: "upload initialization"
    )
    guard let uploadURLValue = startHTTP.value(forHTTPHeaderField: "X-Goog-Upload-URL"),
          let uploadURL = URL(string: uploadURLValue) else {
        throw GeminiTranscriptionError.invalidUploadURL
    }

    let finalizeRequest = makeGeminiUploadFinalizeRequest(
        GeminiUploadFinalizeInput(uploadURL: uploadURL, byteCount: byteCount)
    )
    let (uploadData, uploadResponse) = try await session.upload(
        for: finalizeRequest,
        fromFile: audioURL
    )
    try validateGeminiHTTPResponse(
        data: uploadData,
        response: uploadResponse,
        operation: "file upload"
    )
    return try parseGeminiUploadResponse(uploadData)
}
