//
//  GeminiTranscriptionMode.swift
//  eva
//
//  PURPOSE: Represent Gemini's prerecorded transcription behavior without stringly typed UI state.
//  DOES NOT OWN: Provider selection or API requests.
//  INVARIANTS: Regular maps to verbatim; Smart maps to smart cleanup.
//

import Foundation

enum GeminiTranscriptionMode: String, CaseIterable, Identifiable, Sendable {
    case regular
    case smart

    static let storageKey = "geminiTranscriptionMode"

    var id: String { rawValue }
    var title: String { self == .regular ? "Regular" : "Smart" }
    var apiValue: String { self == .regular ? "verbatim" : "smart" }
    var liveAPIValue: String { self == .regular ? "VERBATIM" : "SMART" }
}
