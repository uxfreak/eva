import Foundation

private struct ContractFailure: Error, CustomStringConvertible {
    let description: String
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw ContractFailure(description: message) }
}

private func apply(
    _ event: DictationSessionEvent,
    to state: inout DictationSessionState
) -> [DictationSessionEffect] {
    let transition = reduceDictationSession(state, event)
    state = transition.state
    return transition.effects
}

@main
struct DictationSessionContractTests {
    static func main() throws {
        try liveFailureCannotStopHeldCapture()
        try silentCaptureEndsWithoutTranscription()
        try backCancelsEveryInFlightAdapter()
        try newPressPreemptsAndStaleCompletionCannotPaste()
        try duplicateReleaseAndDuplicateTranscriptAreIdempotent()
        try capturedSpeechClassificationRejectsAccidentsConservatively()
        try liveCircuitBreakerBoundsRepeatedStartupFailures()
        try siriRemoteBackIsEdgeTriggeredAndIndependentOfMicrophone()
        try siriRemotePostReleaseBounceIsSuppressed()
        try startupBufferPreservesObservedGeminiConnectionWindow()
        print("Dictation session contract tests passed")
    }

    private static func liveFailureCannotStopHeldCapture() throws {
        let id = UUID()
        var state = DictationSessionState.idle
        _ = apply(.begin(sessionID: id, wantsLive: true), to: &state)
        _ = apply(.captureStarted(sessionID: id), to: &state)

        let failureEffects = apply(
            .liveFailed(sessionID: id, reason: "HTTP 503"),
            to: &state
        )
        try require(state.capture == .capturing, "Live failure stopped capture before release")
        try require(
            !failureEffects.contains(.sealCapture(sessionID: id)),
            "Live failure emitted sealCapture while the button was held"
        )
        try require(
            !failureEffects.contains(.transcribeRecorded(sessionID: id)),
            "Live failure transcribed an unsealed file"
        )

        let releaseEffects = apply(.releaseRequested(sessionID: id), to: &state)
        try require(
            releaseEffects == [.sealCapture(sessionID: id)],
            "Release did not become the sole capture-sealing event"
        )
        let sealedEffects = apply(.captureSealed(sessionID: id, hasSpeech: true), to: &state)
        try require(
            sealedEffects == [.transcribeRecorded(sessionID: id)],
            "Sealed audio did not enter recorded fallback"
        )
        let duplicateFailureEffects = apply(
            .liveFailed(sessionID: id, reason: "duplicate callback"),
            to: &state
        )
        try require(
            duplicateFailureEffects.isEmpty,
            "Duplicate Live failure started a second recorded transcription"
        )
    }

    private static func silentCaptureEndsWithoutTranscription() throws {
        let id = UUID()
        var state = DictationSessionState.idle
        _ = apply(.begin(sessionID: id, wantsLive: true), to: &state)
        _ = apply(.captureStarted(sessionID: id), to: &state)
        _ = apply(.releaseRequested(sessionID: id), to: &state)
        let effects = apply(.captureSealed(sessionID: id, hasSpeech: false), to: &state)

        try require(state == .idle, "Silence did not converge to idle")
        try require(
            !effects.contains(.transcribeRecorded(sessionID: id)),
            "Silence started recorded transcription"
        )
        try require(
            effects.contains(.finish(sessionID: id, outcome: .silence)),
            "Silence did not produce an explicit terminal outcome"
        )
    }

    private static func backCancelsEveryInFlightAdapter() throws {
        let id = UUID()
        var state = DictationSessionState.idle
        _ = apply(.begin(sessionID: id, wantsLive: true), to: &state)
        let effects = apply(
            .cancelRequested(sessionID: id, reason: .remoteBack),
            to: &state
        )

        try require(state == .idle, "Remote Back did not converge to idle")
        try require(effects.contains(.cancelLive(sessionID: id)), "Remote Back left Live running")
        try require(
            effects.contains(.cancelRecordedTranscription(sessionID: id)),
            "Remote Back left recorded transcription running"
        )
        try require(effects.contains(.discardAudio(sessionID: id)), "Remote Back retained temp audio")
    }

    private static func newPressPreemptsAndStaleCompletionCannotPaste() throws {
        let oldID = UUID()
        let newID = UUID()
        var state = DictationSessionState.idle
        _ = apply(.begin(sessionID: oldID, wantsLive: true), to: &state)
        _ = apply(.captureStarted(sessionID: oldID), to: &state)
        _ = apply(.releaseRequested(sessionID: oldID), to: &state)
        _ = apply(.captureSealed(sessionID: oldID, hasSpeech: true), to: &state)

        let preemptionEffects = apply(.begin(sessionID: newID, wantsLive: true), to: &state)
        try require(state.sessionID == newID, "New press did not own the session")
        try require(
            preemptionEffects.contains(.finish(sessionID: oldID, outcome: .cancelled(.preempted))),
            "Preemption did not explicitly terminate the old session"
        )

        let staleEffects = apply(
            .recordedTranscript(sessionID: oldID, text: "stale text"),
            to: &state
        )
        try require(staleEffects.isEmpty, "A stale completion emitted effects")
        try require(state.sessionID == newID, "A stale completion mutated the new session")
    }

    private static func duplicateReleaseAndDuplicateTranscriptAreIdempotent() throws {
        let id = UUID()
        var state = DictationSessionState.idle
        _ = apply(.begin(sessionID: id, wantsLive: true), to: &state)
        _ = apply(.captureStarted(sessionID: id), to: &state)
        _ = apply(.liveStarted(sessionID: id), to: &state)
        let firstRelease = apply(.releaseRequested(sessionID: id), to: &state)
        let secondRelease = apply(.releaseRequested(sessionID: id), to: &state)
        try require(firstRelease == [.sealCapture(sessionID: id)], "First release did not seal")
        try require(secondRelease.isEmpty, "Duplicate release emitted another effect")

        _ = apply(.captureSealed(sessionID: id, hasSpeech: true), to: &state)
        let firstTranscript = apply(.liveTranscript(sessionID: id, text: " hello "), to: &state)
        let secondTranscript = apply(.liveTranscript(sessionID: id, text: "duplicate"), to: &state)
        try require(
            firstTranscript == [.deliver(sessionID: id, text: "hello")],
            "First authoritative transcript was not delivered"
        )
        try require(secondTranscript.isEmpty, "Duplicate transcript attempted a second delivery")
    }

    private static func capturedSpeechClassificationRejectsAccidentsConservatively() throws {
        try require(
            classifyCapturedSpeech(CapturedSpeechMetrics(
                duration: 0.2,
                peakDecibels: -12,
                voicedDuration: 0.2
            )) == .discard(.tooShort),
            "A very short accidental press was accepted because it was loud"
        )
        try require(
            classifyCapturedSpeech(CapturedSpeechMetrics(
                duration: 1.0,
                peakDecibels: -10,
                voicedDuration: 0.02
            )) == .discard(.noSustainedVoice),
            "An isolated button click was classified as speech"
        )
        try require(
            classifyCapturedSpeech(CapturedSpeechMetrics(
                duration: 0.6,
                peakDecibels: -44,
                voicedDuration: 0.09
            )) == .transcribe,
            "Conservative quiet-speech boundary was rejected"
        )
    }

    private static func liveCircuitBreakerBoundsRepeatedStartupFailures() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var breaker = GeminiLiveCircuitBreakerState.closed
        var transition = reduceGeminiLiveCircuitBreaker(breaker, .startupFailed(at: start))
        breaker = transition.state
        try require(!transition.didOpen, "Live breaker opened after only one failure")
        try require(allowsGeminiLive(breaker, at: start), "One failure disabled Live")

        transition = reduceGeminiLiveCircuitBreaker(
            breaker,
            .startupFailed(at: start.addingTimeInterval(1))
        )
        breaker = transition.state
        try require(transition.didOpen, "Two consecutive startup failures did not open Live breaker")
        try require(
            !allowsGeminiLive(breaker, at: start.addingTimeInterval(30)),
            "Live breaker did not remain open during its bounded cooldown"
        )
        try require(
            allowsGeminiLive(breaker, at: start.addingTimeInterval(62)),
            "Live breaker did not automatically permit a probe after cooldown"
        )

        breaker = reduceGeminiLiveCircuitBreaker(breaker, .startupSucceeded).state
        try require(breaker == .closed, "Successful Live startup did not reset health state")
    }

    private static func siriRemoteBackIsEdgeTriggeredAndIndependentOfMicrophone() throws {
        var decoder = SiriRemoteMicrophoneDecoder()
        try require(
            decoder.ingest(reportID: 0xFB, bytes: [0xFB, 0x40, 0x00]) == [.backPressed],
            "A2854 System App Menu report did not decode as Back"
        )
        try require(
            decoder.ingest(reportID: 0xFB, bytes: [0xFB, 0x40, 0x00]).isEmpty,
            "Held Back emitted duplicate cancellations"
        )
        try require(
            decoder.ingest(reportID: 0xFB, bytes: [0xFB, 0x00, 0x00]).isEmpty,
            "Back release emitted a user action"
        )
        try require(
            decoder.ingest(reportID: 0xFB, bytes: [0xFB, 0x20, 0x00]) == [.microphonePressed],
            "Microphone press mapping regressed"
        )
        try require(
            decoder.ingest(reportID: 0xFB, bytes: [0xFB, 0x00, 0x00]) == [.microphoneReleased],
            "Microphone release mapping regressed"
        )
    }

    private static func siriRemotePostReleaseBounceIsSuppressed() throws {
        var filter = SiriRemoteButtonEventFilter()

        try require(
            filter.ingest([.microphonePressed], timestamp: 10.0) == [.microphonePressed],
            "Normal microphone press was suppressed"
        )
        try require(
            filter.ingest([.microphoneReleased], timestamp: 12.0) == [.microphoneReleased],
            "Normal microphone release was suppressed"
        )
        try require(
            filter.ingest([.microphonePressed], timestamp: 12.016).isEmpty,
            "Observed 16ms post-release bounce started a replacement session"
        )
        try require(
            filter.ingest([.microphoneReleased], timestamp: 12.046).isEmpty,
            "Release belonging to a suppressed bounce escaped the filter"
        )
        try require(
            filter.ingest([.backPressed], timestamp: 12.050) == [.backPressed],
            "Microphone bounce filtering suppressed Back"
        )
        try require(
            filter.ingest([.microphonePressed], timestamp: 12.250) == [.microphonePressed],
            "A later intentional microphone press was suppressed"
        )
    }

    private static func startupBufferPreservesObservedGeminiConnectionWindow() throws {
        let observedSlowSetup = 4.9
        let conservativeChunkRate = 64.0
        try require(
            StreamingCaptureBufferPolicy.preservesOpeningAudio(
                connectionDelay: observedSlowSetup,
                chunksPerSecond: conservativeChunkRate
            ),
            "The startup queue cannot preserve the observed Gemini connection window"
        )
        try require(
            StreamingCaptureBufferPolicy.chunksRequired(
                connectionDelay: observedSlowSetup,
                chunksPerSecond: conservativeChunkRate
            ) == 314,
            "Startup queue sizing no longer rounds the required chunk count up"
        )
    }
}
