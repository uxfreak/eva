//
//  GeminiTranscriptionTransport.swift
//  eva
//
//  PURPOSE: Represent how Gemini receives audio independently from transcript style.
//  DOES NOT OWN: Provider selection, credentials, recording, or network effects.
//  INVARIANTS: Live is the default fast path; recorded file remains an explicit fallback.
//

import Foundation

enum GeminiTranscriptionTransport: String, CaseIterable, Identifiable, Sendable {
    case live
    case recordedFile

    static let storageKey = "geminiTranscriptionTransport"

    var id: String { rawValue }
    var title: String { self == .live ? "Fast" : "Recorded" }
    var detail: String { self == .live ? "Streams while you speak" : "Uploads after release" }
}
