//
//  GeminiLiveFinalTimeout.swift
//  eva
//
//  PURPOSE: Timing policy for finishing a Gemini Live turn.
//  PURE: Yes (constants).
//  EVIDENCE: 30 Nov 2026, ten real-time paced smoke runs against the live API:
//  eight finals arrived in 0.33-0.57 s; two stalled for 3.3 s and 4.7 s,
//  independent of clip length (a ~20 s clip also finalized in 0.5 s).
//  POLICY: Wait briefly for Live; if it has not answered, start the recorded
//  route in parallel and take whichever transcript arrives first. Live keeps a
//  generous ceiling because the hedge already bounds the user's wait.
//

import Foundation

/// How long after activityEnd Live may run alone before the recorded hedge starts.
let geminiLiveHedgeDelay = Duration.milliseconds(1_200)

/// Hard ceiling on waiting for Live's final transcript.
let geminiLiveFinalTimeout = Duration.seconds(8)

/// How long a set-up, silent Live session waits for the next press after a
/// dictation. 30 Nov 2026: idle set-up sessions survived 20 s and 40 s and were
/// dropped by the server before 70 s; WebSocket pings did not keep one alive.
let geminiLiveStandbyWindow = Duration.seconds(30)
