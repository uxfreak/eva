//
//  ClassifyCapturedSpeech.swift
//  eva
//
//  PURPOSE: Decide whether sealed audio contains enough sustained energy to justify transcription.
//  PURE: Yes. The same metrics always produce the same decision.
//  INPUTS: CapturedSpeechMetrics measured from a completed WAV.
//  OUTPUTS: Transcribe, or a typed local discard reason.
//  INVARIANTS: Brief button noise is rejected; conservative thresholds preserve quiet real speech.
//

import Foundation

func classifyCapturedSpeech(_ metrics: CapturedSpeechMetrics) -> CapturedSpeechDecision {
    guard metrics.duration >= 0.35 else {
        return .discard(.tooShort)
    }

    // Four 1024-frame windows at 48 kHz are about 85 ms. Requiring that
    // much energy above -45 dB rejects isolated remote/button clicks while
    // remaining deliberately permissive for softly spoken words.
    guard metrics.voicedDuration >= 0.08 else {
        return .discard(.noSustainedVoice)
    }

    return .transcribe
}
