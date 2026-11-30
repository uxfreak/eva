//
//  GeminiTranscriptionContracts.swift
//  eva
//
//  PURPOSE: Define typed values crossing Eva, environment, Files API, and Interactions API boundaries.
//  DOES NOT OWN: Network, filesystem, environment, UI, or logging effects.
//  INVARIANTS: API keys never appear in URLs, errors, descriptions, or logs.
//

import Foundation

struct GeminiCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    enum Source: Sendable {
        case environment
        case keychain
    }

    let value: String
    let source: Source

    var description: String { "GeminiCredential(source: \(source))" }
    var debugDescription: String { description }
}

struct GeminiBackendResolution: Sendable {
    let selected: TranscriptionBackend
    let diagnostic: String?
}

struct GeminiUploadedFile: Decodable, Sendable {
    let name: String
    let uri: String
    let mimeType: String

    private enum CodingKeys: String, CodingKey {
        case name
        case uri
        case mimeType
    }
}

struct GeminiUploadResponse: Decodable, Sendable {
    let file: GeminiUploadedFile
}

struct GeminiInteractionResponse: Decodable, Sendable {
    let outputText: String?
    let steps: [GeminiInteractionStep]?

    private enum CodingKeys: String, CodingKey {
        case outputText = "output_text"
        case steps
    }
}

struct GeminiInteractionStep: Decodable, Sendable {
    let type: String?
    let content: [GeminiInteractionContent]?
}

struct GeminiInteractionContent: Decodable, Sendable {
    let type: String?
    let text: String?
}

struct GeminiAPIErrorEnvelope: Decodable, Sendable {
    struct APIError: Decodable, Sendable {
        let code: Int?
        let message: String?
        let status: String?
    }

    let error: APIError?
}

struct GeminiUploadStartInput: Sendable {
    let credential: GeminiCredential
    let byteCount: Int64
    let mimeType: String
    let displayName: String
}

struct GeminiUploadFinalizeInput: Sendable {
    let uploadURL: URL
    let byteCount: Int64
}

struct GeminiInteractionInput: Sendable {
    let credential: GeminiCredential
    let file: GeminiUploadedFile
    let mode: GeminiTranscriptionMode
}

struct GeminiDeleteInput: Sendable {
    let credential: GeminiCredential
    let fileName: String
}

enum GeminiTranscriptionError: LocalizedError, Sendable {
    case credentialUnavailable
    case audioFileUnavailable
    case invalidUploadURL
    case apiFailure(operation: String, statusCode: Int, message: String)
    case invalidResponse(operation: String)
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .credentialUnavailable:
            return "Gemini API key is not configured."
        case .audioFileUnavailable:
            return "The recorded audio file is unavailable."
        case .invalidUploadURL:
            return "Gemini did not return a valid upload destination."
        case .apiFailure(let operation, let statusCode, let message):
            return "Gemini \(operation) failed (HTTP \(statusCode)): \(message)"
        case .invalidResponse(let operation):
            return "Gemini returned an invalid \(operation) response."
        case .emptyTranscript:
            return "Gemini returned an empty transcription."
        }
    }
}
