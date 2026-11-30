//
//  DictationSessionContracts.swift
//  eva
//
//  PURPOSE: Define Eva's provider-independent dictation session state, events, and effects.
//  PURE: Yes. These value types contain no app, audio, network, UI, or filesystem adapters.
//  INPUTS: User intent and identity-tagged completion events from the imperative shell.
//  OUTPUTS: A complete state vocabulary consumed by reduceDictationSession(_:_:).
//  INVARIANTS: Capture follows user intent; only sealed speech can reach fallback; stale IDs are inert.
//

import Foundation

enum DictationInputState: Equatable, Sendable {
    case idle
    case pressed
    case released
}

enum DictationCaptureState: Equatable, Sendable {
    case inactive
    case starting
    case capturing
    case sealing
    case sealed(hasSpeech: Bool)
}

enum DictationLiveState: Equatable, Sendable {
    case notRequested
    case connecting
    case streaming
    case finalizing
    case failed(String)
}

enum DictationResolutionState: Equatable, Sendable {
    case idle
    case waitingForRelease
    case waitingForLive
    case transcribingRecorded
    case readyToDeliver
}

enum DictationDeliveryState: Equatable, Sendable {
    case idle
    case pending
}

enum DictationCancellationReason: String, Equatable, Sendable {
    case escapeKey
    case preempted
    case remoteBack
    case shutdown
    case user
}

enum DictationTerminalOutcome: Equatable, Sendable {
    case cancelled(DictationCancellationReason)
    case delivered
    case failed(String)
    case silence
}

enum DictationPresentationState: Equatable, Sendable {
    case idle
    case listening
    case transcribing
}

struct DictationSessionState: Equatable, Sendable {
    var sessionID: UUID?
    var input: DictationInputState
    var capture: DictationCaptureState
    var live: DictationLiveState
    var resolution: DictationResolutionState
    var delivery: DictationDeliveryState

    static let idle = DictationSessionState(
        sessionID: nil,
        input: .idle,
        capture: .inactive,
        live: .notRequested,
        resolution: .idle,
        delivery: .idle
    )

    var presentation: DictationPresentationState {
        guard sessionID != nil else { return .idle }
        switch input {
        case .pressed:
            return .listening
        case .released:
            return .transcribing
        case .idle:
            return .idle
        }
    }
}

enum DictationSessionEvent: Equatable, Sendable {
    case begin(sessionID: UUID, wantsLive: Bool)
    case captureStarted(sessionID: UUID)
    case liveStarted(sessionID: UUID)
    case liveFailed(sessionID: UUID, reason: String)
    case releaseRequested(sessionID: UUID)
    case captureSealed(sessionID: UUID, hasSpeech: Bool)
    case liveTranscript(sessionID: UUID, text: String)
    case recordedTranscript(sessionID: UUID, text: String)
    case transcriptionFailed(sessionID: UUID, reason: String)
    case cancelRequested(sessionID: UUID, reason: DictationCancellationReason)
    case deliveryCompleted(sessionID: UUID)

    var sessionID: UUID {
        switch self {
        case .begin(let sessionID, _),
             .captureStarted(let sessionID),
             .liveStarted(let sessionID),
             .liveFailed(let sessionID, _),
             .releaseRequested(let sessionID),
             .captureSealed(let sessionID, _),
             .liveTranscript(let sessionID, _),
             .recordedTranscript(let sessionID, _),
             .transcriptionFailed(let sessionID, _),
             .cancelRequested(let sessionID, _),
             .deliveryCompleted(let sessionID):
            return sessionID
        }
    }
}

enum DictationSessionEffect: Equatable, Sendable {
    case beginCapture(sessionID: UUID)
    case beginLive(sessionID: UUID)
    case sealCapture(sessionID: UUID)
    case finalizeLive(sessionID: UUID)
    case transcribeRecorded(sessionID: UUID)
    case deliver(sessionID: UUID, text: String)
    case cancelLive(sessionID: UUID)
    case cancelRecordedTranscription(sessionID: UUID)
    case discardAudio(sessionID: UUID)
    case finish(sessionID: UUID, outcome: DictationTerminalOutcome)
}

struct DictationSessionTransition: Equatable, Sendable {
    let state: DictationSessionState
    let effects: [DictationSessionEffect]
}
