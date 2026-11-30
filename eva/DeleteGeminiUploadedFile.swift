//
//  DeleteGeminiUploadedFile.swift
//  eva
//
//  PURPOSE: Remove uploaded audio immediately after transcription or failure.
//  PURE: No. Performs an HTTPS DELETE request.
//  IN: Remote file identity, credential, and URLSession adapter.
//  OUT: None on success; typed error on failed cleanup.
//

import Foundation

func deleteGeminiUploadedFile(
    _ file: GeminiUploadedFile,
    credential: GeminiCredential,
    session: URLSession
) async throws {
    let request = try makeGeminiDeleteRequest(
        GeminiDeleteInput(credential: credential, fileName: file.name)
    )
    let (data, response) = try await session.data(for: request)
    try validateGeminiHTTPResponse(
        data: data,
        response: response,
        operation: "remote file cleanup"
    )
}
