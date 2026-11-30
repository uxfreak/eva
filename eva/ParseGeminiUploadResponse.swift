//
//  ParseGeminiUploadResponse.swift
//  eva
//
//  PURPOSE: Validate Files API JSON before it enters the transcription shell.
//  PURE: Yes.
//  IN: Raw response bytes.
//  OUT: A typed remote file reference.
//

import Foundation

func parseGeminiUploadResponse(_ data: Data) throws -> GeminiUploadedFile {
    guard let response = try? JSONDecoder().decode(GeminiUploadResponse.self, from: data),
          response.file.name.hasPrefix("files/"),
          !response.file.uri.isEmpty,
          !response.file.mimeType.isEmpty else {
        throw GeminiTranscriptionError.invalidResponse(operation: "file upload")
    }
    return response.file
}
