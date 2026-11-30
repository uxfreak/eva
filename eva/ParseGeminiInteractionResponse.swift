//
//  ParseGeminiInteractionResponse.swift
//  eva
//
//  PURPOSE: Extract authoritative transcript text from supported Interactions API shapes.
//  PURE: Yes.
//  IN: Raw response bytes.
//  OUT: A non-empty normalized transcript.
//  INVARIANTS: Only model_output text is accepted when output_text is absent.
//

import Foundation

func parseGeminiInteractionResponse(_ data: Data) throws -> String {
    guard let response = try? JSONDecoder().decode(GeminiInteractionResponse.self, from: data) else {
        throw GeminiTranscriptionError.invalidResponse(operation: "transcription")
    }

    if let outputText = response.outputText?.trimmingCharacters(in: .whitespacesAndNewlines),
       !outputText.isEmpty {
        return outputText
    }

    let modelSteps = (response.steps ?? []).filter { $0.type == "model_output" }
    let content = modelSteps.flatMap { $0.content ?? [] }
    let textContent = content.filter { $0.type == "text" }
    let chunks = textContent.compactMap { item -> String? in
        guard let value = item.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }
    let text = chunks.joined(separator: "\n")

    guard !text.isEmpty else {
        throw GeminiTranscriptionError.emptyTranscript
    }
    return text
}
