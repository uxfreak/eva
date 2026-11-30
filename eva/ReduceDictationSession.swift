//
//  ReduceDictationSession.swift
//  eva
//
//  PURPOSE: Reduce one identity-tagged event into Eva's next dictation state and explicit effects.
//  PURE: Yes. The function is deterministic and performs no I/O.
//  INPUTS: Current DictationSessionState and one DictationSessionEvent.
//  OUTPUTS: The next state plus effects for RecordingCoordinator to interpret.
//  INVARIANTS: Provider failure never seals capture; fallback only sees sealed speech; delivery occurs once.
//

import Foundation

func reduceDictationSession(
    _ state: DictationSessionState,
    _ event: DictationSessionEvent
) -> DictationSessionTransition {
    if case .begin(let newSessionID, let wantsLive) = event {
        var effects: [DictationSessionEffect] = []
        if let oldSessionID = state.sessionID {
            effects.append(.cancelLive(sessionID: oldSessionID))
            effects.append(.cancelRecordedTranscription(sessionID: oldSessionID))
            effects.append(.discardAudio(sessionID: oldSessionID))
            effects.append(.finish(sessionID: oldSessionID, outcome: .cancelled(.preempted)))
        }

        let next = DictationSessionState(
            sessionID: newSessionID,
            input: .pressed,
            capture: .starting,
            live: wantsLive ? .connecting : .notRequested,
            resolution: .waitingForRelease,
            delivery: .idle
        )
        effects.append(.beginCapture(sessionID: newSessionID))
        if wantsLive {
            effects.append(.beginLive(sessionID: newSessionID))
        }
        return DictationSessionTransition(state: next, effects: effects)
    }

    guard state.sessionID == event.sessionID else {
        return DictationSessionTransition(state: state, effects: [])
    }

    var next = state
    var effects: [DictationSessionEffect] = []
    let sessionID = event.sessionID

    switch event {
    case .begin:
        break

    case .captureStarted:
        guard state.capture == .starting else { break }
        next.capture = .capturing

    case .liveStarted:
        guard case .connecting = state.live else { break }
        next.live = .streaming
        if state.input == .released, state.capture == .sealed(hasSpeech: true) {
            next.live = .finalizing
            next.resolution = .waitingForLive
            effects.append(.finalizeLive(sessionID: sessionID))
        }

    case .liveFailed(_, let reason):
        guard state.delivery == .idle,
              state.resolution != .readyToDeliver,
              state.resolution != .transcribingRecorded else { break }
        next.live = .failed(reason)
        if state.input == .released, state.capture == .sealed(hasSpeech: true) {
            next.resolution = .transcribingRecorded
            effects.append(.transcribeRecorded(sessionID: sessionID))
        }

    case .releaseRequested:
        guard state.input == .pressed else { break }
        next.input = .released
        switch state.capture {
        case .starting, .capturing:
            next.capture = .sealing
            effects.append(.sealCapture(sessionID: sessionID))
        case .sealed(hasSpeech: true):
            switch state.live {
            case .streaming:
                next.live = .finalizing
                next.resolution = .waitingForLive
                effects.append(.finalizeLive(sessionID: sessionID))
            case .connecting:
                next.resolution = .waitingForLive
            case .notRequested, .failed:
                next.resolution = .transcribingRecorded
                effects.append(.transcribeRecorded(sessionID: sessionID))
            case .finalizing:
                next.resolution = .waitingForLive
            }
        case .sealed(hasSpeech: false), .inactive, .sealing:
            break
        }

    case .captureSealed(_, let hasSpeech):
        guard state.input == .released,
              state.capture == .sealing else { break }
        next.capture = .sealed(hasSpeech: hasSpeech)
        guard hasSpeech else {
            next = .idle
            effects.append(.cancelLive(sessionID: sessionID))
            effects.append(.discardAudio(sessionID: sessionID))
            effects.append(.finish(sessionID: sessionID, outcome: .silence))
            break
        }

        switch state.live {
        case .streaming:
            next.live = .finalizing
            next.resolution = .waitingForLive
            effects.append(.finalizeLive(sessionID: sessionID))
        case .connecting:
            next.resolution = .waitingForLive
        case .notRequested, .failed:
            next.resolution = .transcribingRecorded
            effects.append(.transcribeRecorded(sessionID: sessionID))
        case .finalizing:
            next.resolution = .waitingForLive
        }

    case .liveTranscript(_, let text):
        // Live text counts only while resolution is waiting on Live for sealed
        // speech. Once the session fell back to the recorded route (or was not
        // released yet), a late Live result must not race the fallback.
        guard state.delivery == .idle,
              state.resolution == .waitingForLive,
              state.capture == .sealed(hasSpeech: true) else { break }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            next.live = .failed("Live returned an empty transcript")
            if state.capture == .sealed(hasSpeech: true) {
                next.resolution = .transcribingRecorded
                effects.append(.transcribeRecorded(sessionID: sessionID))
            }
            break
        }
        next.resolution = .readyToDeliver
        next.delivery = .pending
        effects.append(.deliver(sessionID: sessionID, text: trimmed))

    case .recordedTranscript(_, let text):
        guard state.delivery == .idle,
              state.resolution == .transcribingRecorded else { break }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            next = .idle
            effects.append(.discardAudio(sessionID: sessionID))
            effects.append(.finish(
                sessionID: sessionID,
                outcome: .failed("Transcription returned no text")
            ))
            break
        }
        next.resolution = .readyToDeliver
        next.delivery = .pending
        effects.append(.deliver(sessionID: sessionID, text: trimmed))

    case .transcriptionFailed(_, let reason):
        guard state.delivery == .idle else { break }
        next = .idle
        effects.append(.discardAudio(sessionID: sessionID))
        effects.append(.finish(sessionID: sessionID, outcome: .failed(reason)))

    case .cancelRequested(_, let reason):
        next = .idle
        effects.append(.cancelLive(sessionID: sessionID))
        effects.append(.cancelRecordedTranscription(sessionID: sessionID))
        effects.append(.discardAudio(sessionID: sessionID))
        effects.append(.finish(sessionID: sessionID, outcome: .cancelled(reason)))

    case .deliveryCompleted:
        guard state.delivery == .pending else { break }
        next = .idle
        effects.append(.discardAudio(sessionID: sessionID))
        effects.append(.finish(sessionID: sessionID, outcome: .delivered))
    }

    return DictationSessionTransition(state: next, effects: effects)
}
