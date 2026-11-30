//
//  CapturedSpeechContracts.swift
//  eva
//
//  PURPOSE: Describe measurable audio evidence and Eva's conservative local speech decision.
//  PURE: Yes. These are provider-independent value contracts.
//  INPUTS: Duration and energy measurements from a sealed audio file.
//  OUTPUTS: Typed evidence and a reasoned decision used before network transcription.
//  INVARIANTS: Silence decisions are local, deterministic, and never depend on provider output.
//

import Foundation

struct CapturedSpeechMetrics: Equatable, Sendable {
    let duration: TimeInterval
    let peakDecibels: Double
    let voicedDuration: TimeInterval
}

enum CapturedSpeechRejection: String, Equatable, Sendable {
    case tooShort
    case noSustainedVoice
}

enum CapturedSpeechDecision: Equatable, Sendable {
    case transcribe
    case discard(CapturedSpeechRejection)
}
