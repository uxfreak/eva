//
//  GeminiLiveFinalTimeout.swift
//  eva
//
//  PURPOSE: Bound the wait for Gemini Live's final transcript after activityEnd.
//  PURE: Yes.
//  IN: Seconds of audio streamed in the turn.
//  OUT: How long to wait before falling back to the recorded route.
//  EVIDENCE: 30 Nov 2026 smoke runs, real-time paced: a 3 s clip finalized in
//  0.57 s, a ~20 s clip in 3.3 s. Finalization grows with turn length, so a
//  fixed 3 s limit discarded healthy long dictations.
//

import Foundation

func geminiLiveFinalTimeout(audioSeconds: Double) -> Duration {
    let base = 3.0
    let perAudioSecond = 0.15
    let ceiling = 12.0
    let seconds = min(ceiling, base + perAudioSecond * max(0, audioSeconds))
    return .milliseconds(Int((seconds * 1000).rounded()))
}
