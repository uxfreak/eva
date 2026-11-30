//
//  MakeGeminiUploadStartRequest.swift
//  eva
//
//  PURPOSE: Build the first resumable Files API request.
//  PURE: Yes.
//  IN: Credential, file metadata, and display name.
//  OUT: A URLRequest with the API key only in a header.
//

import Foundation

func makeGeminiUploadStartRequest(_ input: GeminiUploadStartInput) throws -> URLRequest {
    let endpoint = URL(string: "https://generativelanguage.googleapis.com/upload/v1beta/files")!
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue(input.credential.value, forHTTPHeaderField: "x-goog-api-key")
    request.setValue("resumable", forHTTPHeaderField: "X-Goog-Upload-Protocol")
    request.setValue("start", forHTTPHeaderField: "X-Goog-Upload-Command")
    request.setValue(String(input.byteCount), forHTTPHeaderField: "X-Goog-Upload-Header-Content-Length")
    request.setValue(input.mimeType, forHTTPHeaderField: "X-Goog-Upload-Header-Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(
        withJSONObject: ["file": ["display_name": input.displayName]],
        options: [.sortedKeys]
    )
    return request
}
