//
//  MakeGeminiInteractionRequest.swift
//  eva
//
//  PURPOSE: Build a prerecorded Gemini 3.5 Transcribe request with an explicit mode.
//  PURE: Yes.
//  IN: Credential, uploaded audio reference, and Regular or Smart mode.
//  OUT: A URLRequest for interactions.create.
//

import Foundation

func makeGeminiInteractionRequest(_ input: GeminiInteractionInput) throws -> URLRequest {
    let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.setValue(input.credential.value, forHTTPHeaderField: "x-goog-api-key")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(
        withJSONObject: [
            "model": "gemini-3.5-transcribe",
            "input": [
                [
                    "type": "audio",
                    "uri": input.file.uri,
                    "mime_type": input.file.mimeType,
                ],
            ],
            "generation_config": [
                "transcription_config": [
                    "mode": ["type": input.mode.apiValue],
                ],
            ],
        ],
        options: [.sortedKeys]
    )
    return request
}
