//
//  CodexTranscriber.swift
//  eva
//
//  PURPOSE: Transcribe a recording through ChatGPT's dictation endpoint with the user's local Codex
//           sign-in (spec §6.7). Unofficial and personal-use: it may break without notice.
//  PROTOCOL: docs/codex-reference/codex_transcribe.mjs (traced and tested 30 Nov 2026).
//  INVARIANTS: Reads ~/.codex/auth.json at each call; never refreshes or writes tokens (a refresh
//              outside Codex rotates the refresh token and can sign Codex out). Never logs the token.
//

import Foundation

struct CodexCredential: Sendable {
    let accessToken: String
    let accountID: String?

    nonisolated static var authFileURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/auth.json")
    }

    nonisolated static func load() -> CodexCredential? {
        guard let data = try? Data(contentsOf: authFileURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = object["tokens"] as? [String: Any],
              let token = tokens["access_token"] as? String, !token.isEmpty else { return nil }
        return CodexCredential(accessToken: token, accountID: tokens["account_id"] as? String)
    }
}

enum CodexTranscriptionError: LocalizedError {
    case notSignedIn
    case http(Int)
    case malformedResponse

    var errorDescription: String? {
        switch self {
        case .notSignedIn: "No ChatGPT sign-in found; open Codex and sign in"
        case .http(401): "Codex sign-in expired; open Codex to refresh it"
        case .http(let code): "Codex transcription failed (HTTP \(code))"
        case .malformedResponse: "Codex returned an unreadable response"
        }
    }
}

nonisolated func transcribeWithCodex(audioURL: URL, language: String?) async throws -> String {
    guard let credential = CodexCredential.load() else { throw CodexTranscriptionError.notSignedIn }
    let audio = try Data(contentsOf: audioURL)
    let boundary = "eva-\(UUID().uuidString)"
    var body = Data()
    func field(_ name: String, _ value: String) {
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
    }
    body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"codex.wav\"\r\nContent-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
    body.append(audio)
    body.append("\r\n".data(using: .utf8)!)
    if let language, !language.isEmpty { field("language", language) }
    field("dictation_session_id", UUID().uuidString.lowercased())
    field("attempt_id", UUID().uuidString.lowercased())
    body.append("--\(boundary)--\r\n".data(using: .utf8)!)

    var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/transcribe")!)
    request.httpMethod = "POST"
    request.timeoutInterval = 30
    request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    request.setValue("Bearer \(credential.accessToken)", forHTTPHeaderField: "Authorization")
    if let account = credential.accountID { request.setValue(account, forHTTPHeaderField: "ChatGPT-Account-Id") }

    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    let session = URLSession(configuration: configuration)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.upload(for: request, from: body)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else { throw CodexTranscriptionError.http(status) }
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let text = object["text"] as? String else { throw CodexTranscriptionError.malformedResponse }
    return text.trimmingCharacters(in: .whitespacesAndNewlines)
}
