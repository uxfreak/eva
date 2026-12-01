//
//  RecordingCoordinator.swift
//  eva
//
//  Coordinates the floating orb recording flow
//

import AppKit
import AVFoundation
import Combine
import Speech
import SwiftUI

final class RecordingCoordinator: ObservableObject {
    static let shared = RecordingCoordinator()

    enum SessionPhase: String {
        case idle
        case starting
        case recording
        case transcribing
    }

    private let recorder = AudioRecorder()
    private let orb = FloatingOrbController.shared
    private let readout = DictationReadout.shared
    private let history = HistoryStore.shared
    private let notch = NotchController.shared
    private let feedback = FeedbackManager.shared
    private var cancellables = Set<AnyCancellable>()
    private var escapeMonitor: Any?
    private var sessionTask: Task<Void, Never>?
    private var bufferForwardingTask: Task<Void, Error>?
    private var cloudStartTask: Task<Void, Error>?
    private var releaseTailTask: Task<Void, Never>?
    private var resolutionTask: Task<Void, Never>?
    private var retainedAudioURL: URL?
    private var dictationState = DictationSessionState.idle
    private var activeSessionID: UUID?
    private var geminiLiveCircuitBreaker = GeminiLiveCircuitBreakerState.closed

    /// The Gemini Live transcriber owned by the current session. Each session
    /// creates its own, so a stale session's completion, failure or cancel can
    /// only ever touch the instance it captured, never a newer session's.
    private var liveTranscriber: (any LiveDictationTranscriber)?
    private var isCodexSession = false
    /// A set-up, silent Live session kept briefly after a dictation so the next
    /// press skips token, connect and setup. No audio is sent until a press.
    private struct LiveStandby {
        let live: GeminiLiveTranscriber
        let mode: GeminiTranscriptionMode
        let language: String
        let prepare: Task<Void, any Error>
        let expiry: Task<Void, Never>
    }
    private var liveStandby: LiveStandby?

    /// Set when the recorded Gemini hedge already failed during Live
    /// finalization, so the fallback goes straight to local transcription.
    private var skipRecordedGemini = false

    /// Clipboard restore that waits for the target app to read Eva's Cmd+V.
    private var pendingClipboardRestore: PendingClipboardRestore?

    private struct PendingClipboardRestore {
        let id: UUID
        let snapshot: EvaPasteboardSnapshot
        let changeCount: Int
        let task: Task<Void, Never>
    }

    /// Apps read the pasteboard asynchronously after Cmd+V. Electron apps,
    /// remote desktops and busy apps can take several hundred milliseconds,
    /// so the user's clipboard comes back only after this delay.
    private static let clipboardRestoreDelay = Duration.milliseconds(750)

    /// Keep the audio tap alive long enough to flush at least two 4096-frame
    /// buffers at 48 kHz after a push-to-talk release. This protects the final
    /// phoneme without adding an open-ended silence detector to the hot path.
    private static let releaseTailDuration = Duration.milliseconds(200)

    private var focusedElement: AXUIElement?
    private var lastFrontmostPID: pid_t = 0
    private var lastFrontmostWindowID: CGWindowID = 0
    private var lastFrontmostWindowBounds: CGRect = .zero

    @Published private(set) var isActive = false
    @Published private(set) var audioLevel: Float = 0.0
    @Published private(set) var phase: SessionPhase = .idle

    /// Current indicator session ID - used to prevent stale hide() calls
    private var currentSessionID: UUID?

    /// Whether to use the floating orb (experimental) or notch indicator
    private var useFloatingOrb: Bool {
        UserDefaults.standard.bool(forKey: "useFloatingOrb")
    }

    /// Whether to use streaming transcription (real-time, lower latency)
    /// Disabled: Speech.framework crashes on macOS 26.2 beta (radar pending)
    private var useStreamingTranscription: Bool {
        false // UserDefaults.standard.bool(forKey: "useStreamingTranscription")
    }

    /// Whether the current recording session is using streaming mode
    private var isStreamingSession = false

    /// Recorder shape is frozen independently from provider health. A Live
    /// startup failure changes resolution routing, never how capture is sealed.
    private var usesStreamingRecorder = false

    /// Whether the current session is using Anthropic cloud STT
    private var isAnthropicSession = false

    /// Whether the current session is using Gemini's low-latency Live transport.
    private var isGeminiLiveSession = false

    /// Backend resolved once at session start so settings changes cannot alter
    /// an in-flight recording.
    private var activeTranscriptionBackend: TranscriptionBackend = .local

    /// Gemini behavior is also frozen at session start so changing Settings
    /// mid-recording cannot reinterpret audio that is already being captured.
    private var activeGeminiTranscriptionMode: GeminiTranscriptionMode = .regular

    /// Gemini delivery is frozen with mode/provider so a Settings change cannot
    /// switch transport underneath an in-flight recording.
    private var activeGeminiTranscriptionTransport: GeminiTranscriptionTransport = .live

    private init() {
        setupNotifications()
        prefetchGeminiLiveToken()
    }

    /// Fetch the next Live token ahead of the press when Live is the route.
    private func prefetchGeminiLiveToken() {
        guard loadTranscriptionBackend() == .gemini,
              loadGeminiTranscriptionTransport() == .live,
              let credential = GeminiTranscriber.shared.credential else { return }
        GeminiLiveTokenStore.shared.prefetch(credential: credential)
    }

    /// Open a silent Live session for the next press; it closes itself after
    /// geminiLiveStandbyWindow.
    private func armLiveStandby(mode: GeminiTranscriptionMode) {
        cancelLiveStandby()
        let live = GeminiLiveTranscriber()
        let language = TranscriptionLanguage.load().code
        let prepare = Task { @MainActor in
            try await live.prepare(mode: mode, languageCode: language)
        }
        let expiry = Task { @MainActor [weak self] in
            try? await Task.sleep(for: geminiLiveStandbyWindow)
            guard !Task.isCancelled, let self, self.liveStandby?.live === live else { return }
            self.cancelLiveStandby()
        }
        liveStandby = LiveStandby(live: live, mode: mode, language: language, prepare: prepare, expiry: expiry)
    }

    /// The standby for this mode, removed from the coordinator; nil otherwise.
    private func takeLiveStandby(mode: GeminiTranscriptionMode) -> LiveStandby? {
        guard let standby = liveStandby else { return nil }
        liveStandby = nil
        standby.expiry.cancel()
        guard standby.mode == mode,
              standby.language == TranscriptionLanguage.load().code,
              standby.live.state == .connecting || standby.live.state == .ready else {
            standby.prepare.cancel()
            standby.live.cancel()
            return nil
        }
        return standby
    }

    private func cancelLiveStandby() {
        guard let standby = liveStandby else { return }
        liveStandby = nil
        standby.expiry.cancel()
        standby.prepare.cancel()
        standby.live.cancel()
    }

    private func setupNotifications() {
        // Toggle recording on keyDown - captures focus on start, pastes on stop
        NotificationCenter.default.publisher(for: .evaToggleRecordingHotkey)
            .sink { [weak self] _ in
                self?.toggleRecording()
            }
            .store(in: &cancellables)

        // Push-to-talk: Start recording (Fn key pressed)
        NotificationCenter.default.publisher(for: .evaStartRecordingHotkey)
            .sink { [weak self] _ in
                self?.startRecordingIfNeeded()
            }
            .store(in: &cancellables)

        // Push-to-talk: Stop recording (Fn key released)
        NotificationCenter.default.publisher(for: .evaStopRecordingHotkey)
            .sink { [weak self] _ in
                self?.stopRecordingIfNeeded()
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .evaCancelRecording)
            .sink { [weak self] _ in
                self?.cancelCurrentSession(reason: .remoteBack)
            }
            .store(in: &cancellables)

        // Speakers down while listening, so call audio doesn't leak into the mic.
        readout.$state
            .map { $0 == .listening }
            .removeDuplicates()
            .sink { [weak self] listening in
                guard self != nil else { return }
                if listening {
                    Task { @MainActor in
                        // Let the loud part of the start sound play; ducking mid-sound clips it.
                        // The sound starts once the mic is live, so wait (briefly) for it to begin.
                        var remaining: TimeInterval?
                        for _ in 0..<25 {
                            remaining = FeedbackManager.shared.startSoundBodyRemaining
                            if remaining != nil { break }
                            try? await Task.sleep(for: .milliseconds(20))
                        }
                        if let remaining, remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
                        if DictationReadout.shared.state == .listening { SystemAudioDucker.shared.duck() }
                    }
                } else {
                    SystemAudioDucker.shared.restore()
                }
            }
            .store(in: &cancellables)

        recorder.$audioLevel
            .sink { [weak self] level in
                guard let self = self else { return }
                self.audioLevel = level
                self.readout.level = level
                if self.useFloatingOrb {
                    self.orb.setAudioLevel(level)
                } else {
                    self.notch.setAudioLevel(level)
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Indicator Abstraction

    private func showIndicator() -> UUID {
        if useFloatingOrb {
            return orb.show(near: focusedElement, appPID: lastFrontmostPID, windowBounds: lastFrontmostWindowBounds)
        } else {
            return notch.show()
        }
    }

    private func hideIndicator(sessionID: UUID?) {
        if useFloatingOrb {
            orb.hide(sessionID: sessionID)
        } else {
            notch.hide(sessionID: sessionID)
        }
    }

    private func setIndicatorState(_ state: FloatingOrbController.OrbState) {
        switch state {
        case .listening: readout.set(.listening)
        case .transcribing: readout.set(.writing)
        case .success: readout.set(.pasted(seconds: readout.secondsSinceRelease))
        case .error: readout.set(.failed)
        case .idle: break
        }
        if useFloatingOrb {
            orb.setState(state)
        } else {
            notch.setState(state)
        }
    }

    private func flashIndicatorError() {
        if useFloatingOrb {
            orb.flashError()
        } else {
            notch.flashError()
        }
    }

    /// Apply one pure transition and project its state into the legacy phase
    /// property consumed by SwiftUI. Async completions are inert unless their
    /// logical session identity still owns the machine.
    @discardableResult
    private func advance(_ event: DictationSessionEvent) -> [DictationSessionEffect] {
        let transition = reduceDictationSession(dictationState, event)
        dictationState = transition.state

        switch transition.state.presentation {
        case .idle:
            phase = .idle
        case .listening:
            phase = transition.state.capture == .starting ? .starting : .recording
        case .transcribing:
            phase = .transcribing
        }
        return transition.effects
    }

    private func isCurrentSession(_ sessionID: UUID) -> Bool {
        activeSessionID == sessionID && dictationState.sessionID == sessionID
    }

    func toggleRecording() {
        if phase == .recording {
            stopRecording()
        } else if phase == .starting {
            stopDuringStartIfPossible()
        } else {
            startRecording()
        }
    }

    /// Start recording if not already recording (for push-to-talk)
    func startRecordingIfNeeded() {
        if phase != .idle {
            cancelCurrentSession(reason: .preempted)
        }
        startRecording()
    }

    /// Stop recording if currently recording (for push-to-talk)
    func stopRecordingIfNeeded() {
        if phase == .starting {
            stopDuringStartIfPossible()
        } else if phase == .recording {
            stopRecording()
        }
    }

    private func startRecording() {
        if phase != .idle {
            cancelCurrentSession(reason: .preempted)
        }

        releaseTailTask?.cancel()
        releaseTailTask = nil
        resolutionTask?.cancel()
        resolutionTask = nil

        let requestedBackend = loadTranscriptionBackend()
        if requestedBackend == .anthropic {
            // Claude Code can rotate OAuth while Eva remains running.
            AnthropicTranscriber.shared.prepareForRecording()
        }
        let backendResolution = resolveTranscriptionBackend(
            requested: requestedBackend,
            hasAnthropicCredential: AnthropicTranscriber.shared.hasToken,
            hasGeminiCredential: GeminiTranscriber.shared.hasCredential,
            hasCodexCredential: requestedBackend == .codex && CodexCredential.load() != nil
        )
        activeTranscriptionBackend = backendResolution.selected
        activeGeminiTranscriptionMode = loadGeminiTranscriptionMode()
        activeGeminiTranscriptionTransport = loadGeminiTranscriptionTransport()
        isAnthropicSession = activeTranscriptionBackend == .anthropic
        isCodexSession = activeTranscriptionBackend == .codex
        // "Live session" covers both streaming routes: Gemini Live and Codex dictation.
        isGeminiLiveSession = isCodexSession || (activeTranscriptionBackend == .gemini
            && activeGeminiTranscriptionTransport == .live
            && allowsGeminiLive(geminiLiveCircuitBreaker, at: Date()))
        isStreamingSession = activeTranscriptionBackend == .local && useStreamingTranscription
        if let diagnostic = backendResolution.diagnostic {
            logWarning(diagnostic)
        }
        if !isGeminiLiveSession {
            cancelLiveStandby()
        }
        if activeTranscriptionBackend == .gemini,
           activeGeminiTranscriptionTransport == .live,
           !isGeminiLiveSession {
            let remaining = max(
                0,
                geminiLiveCircuitBreaker.openUntil?.timeIntervalSinceNow ?? 0
            )
            logWarning("Gemini Live temporarily paused after repeated startup failures; using Recorded for this session (retry in \(Int(ceil(remaining)))s)")
        }

        let sessionID = UUID()
        activeSessionID = sessionID
        let wantsLive = isAnthropicSession || isGeminiLiveSession
        usesStreamingRecorder = wantsLive || isStreamingSession
        let effects = advance(.begin(sessionID: sessionID, wantsLive: wantsLive))
        guard effects.contains(.beginCapture(sessionID: sessionID)) else {
            logError("Dictation state machine refused a new capture")
            activeSessionID = nil
            return
        }
        sessionTask = Task { @MainActor in
            await performRecording(sessionID: sessionID)
        }
    }

    private func performRecording(sessionID: UUID) async {
        // A rapid press/release can cancel a just-created Task before it gets
        // its first MainActor timeslice. Stale startup work must not capture
        // focus or create UI after cancelCurrentSession() has cleared identity.
        guard !Task.isCancelled, isCurrentSession(sessionID) else {
            logDebug("Ignoring stale recording startup before UI presentation")
            return
        }

        // Capture focus context - needed for pasting back to the correct app
        // For orb mode: also needed for positioning
        // Do this first while the target app is still frontmost
        captureFocusContextQuick()

        guard !Task.isCancelled, isCurrentSession(sessionID) else {
            logDebug("Ignoring stale recording startup after focus capture")
            return
        }

        // For notch mode: show indicator immediately for instant visual feedback
        // The notch position is fixed, doesn't need focus context
        if !useFloatingOrb {
            currentSessionID = showIndicator()
            setIndicatorState(.listening)
        }

        do {
            try await recorder.requestPermission()
            try Task.checkCancellation()
            guard isCurrentSession(sessionID) else { return }

            // For orb mode: show indicator after permission (needs focus context for positioning)
            if useFloatingOrb {
                currentSessionID = showIndicator()
                setIndicatorState(.listening)
            }

            try Task.checkCancellation()

            if isAnthropicSession || isGeminiLiveSession {
                // Cloud Live STT: retain a WAV fallback while sending the same
                // ordered buffers over the selected WebSocket transport.
                let bufferStream = try recorder.startStreaming()
                guard let format = recorder.inputFormat else {
                    throw RecorderError.engineStartFailed("No input format available")
                }
                // Begin feedback as soon as the microphone is live. Connection
                // setup continues concurrently while a bounded stream retains
                // the opening audio.
                isActive = true
                _ = advance(.captureStarted(sessionID: sessionID))
                feedback.feedbackRecordingStarted()
                startEscapeMonitor()

                // Freeze the route for this session's tasks; they must never
                // read coordinator flags that a later session may change.
                let mode = activeGeminiTranscriptionMode
                let codex = isCodexSession
                let standby = isGeminiLiveSession && !codex ? takeLiveStandby(mode: mode) : nil
                let live: (any LiveDictationTranscriber)? = !isGeminiLiveSession ? nil
                    : codex ? CodexLiveTranscriber() : (standby?.live ?? GeminiLiveTranscriber())
                liveTranscriber = live
                let languageCode = TranscriptionLanguage.load().code
                live?.onInterim = { [weak self] text in
                    guard let self, self.isCurrentSession(sessionID) else { return }
                    self.readout.liveText = text
                }
                let startTask = Task {
                    if let live, let standby {
                        do {
                            try await standby.prepare.value
                            try await standby.live.begin(inputFormat: format)
                            logInfo("Gemini Live: started on the standby session")
                            return
                        } catch {
                            try Task.checkCancellation()
                            logInfo("Gemini Live: standby unusable (\(error.localizedDescription)); starting fresh")
                        }
                        try await live.startStreaming(inputFormat: format, mode: mode, languageCode: languageCode)
                    } else if let live {
                        try await live.startStreaming(inputFormat: format, mode: mode, languageCode: languageCode)
                    } else {
                        try await AnthropicTranscriber.shared.startStreaming(inputFormat: format)
                    }
                }
                cloudStartTask = startTask
                do {
                    try await startTask.value
                } catch {
                    // Only the Live route failed; microphone capture continues.
                    handleLiveStartupFailure(error, sessionID: sessionID, live: live)
                    return
                }
                cloudStartTask = nil
                try Task.checkCancellation()
                guard isCurrentSession(sessionID) else {
                    live?.cancel()
                    return
                }

                let startupBuffer = recorder.streamingBufferDiagnostics()
                guard startupBuffer.droppedChunks == 0 else {
                    // The opening words are gone from the stream, but the WAV
                    // has them all. Use the recorded route after release.
                    handleLiveStartupFailure(
                        LiveOpeningAudioLost(
                            dropped: startupBuffer.droppedChunks,
                            published: startupBuffer.publishedChunks
                        ),
                        sessionID: sessionID,
                        live: live
                    )
                    return
                }
                logInfo(
                    "AudioRecorder: Live transport ready after retaining "
                    + "\(startupBuffer.publishedChunks) opening chunks"
                )

                if live is GeminiLiveTranscriber {
                    geminiLiveCircuitBreaker = reduceGeminiLiveCircuitBreaker(
                        geminiLiveCircuitBreaker,
                        .startupSucceeded
                    ).state
                }

                // The bounded AsyncStream retained the opening audio while the
                // socket connected. Drain it only once sends are accepted.
                bufferForwardingTask = Task {
                    for await chunk in bufferStream {
                        guard !Task.isCancelled else { break }
                        if let live {
                            try await live.feedBuffer(chunk.buffer)
                        } else {
                            AnthropicTranscriber.shared.feedBuffer(chunk.buffer)
                        }
                    }
                }
                let effects = advance(.liveStarted(sessionID: sessionID))
                dispatchResolutionEffects(effects, sessionID: sessionID)
            } else if isStreamingSession {
                // Streaming mode: start engine and feed buffers to transcriber in parallel
                let bufferStream = try recorder.startStreaming()
                guard let format = recorder.inputFormat else {
                    throw RecorderError.engineStartFailed("No input format available")
                }
                // Start transcription in parallel — it processes audio as it arrives
                try await LocalTranscriber.shared.startStreaming(bufferStream: bufferStream, format: format)
                try Task.checkCancellation()
                isActive = true
                _ = advance(.captureStarted(sessionID: sessionID))
                feedback.feedbackRecordingStarted()
                startEscapeMonitor()
            } else {
                // Legacy mode: file-based recording
                try recorder.start()
                isActive = true
                _ = advance(.captureStarted(sessionID: sessionID))
                feedback.feedbackRecordingStarted()
                startEscapeMonitor()
            }

        } catch is CancellationError {
            if activeSessionID == sessionID {
                cancelCurrentSession(reason: .user)
            }
        } catch {
            // Permission, microphone or engine failure: nothing usable was
            // captured. A stale session's failure must not touch shared state.
            guard isCurrentSession(sessionID) else { return }
            deleteTemporaryAudio(at: recorder.stopAll())
            logError("Recording could not start: \(error.localizedDescription)")
            let effects = advance(.transcriptionFailed(
                sessionID: sessionID,
                reason: error.localizedDescription
            ))
            dispatchResolutionEffects(effects, sessionID: sessionID)
        }
    }

    /// The Live route failed to start (or lost opening audio) while capture
    /// continues. Identity is checked before any shared state is touched.
    private func handleLiveStartupFailure(
        _ error: Error,
        sessionID: UUID,
        live: (any LiveDictationTranscriber)?
    ) {
        live?.cancel()
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }

        cloudStartTask = nil
        if live == nil {
            AnthropicTranscriber.shared.cancel()
        }
        if liveTranscriber === live {
            liveTranscriber = nil
        }
        let wasGeminiLive = live is GeminiLiveTranscriber
        if wasGeminiLive {
            let breaker = reduceGeminiLiveCircuitBreaker(
                geminiLiveCircuitBreaker,
                .startupFailed(at: Date())
            )
            geminiLiveCircuitBreaker = breaker.state
            if breaker.didOpen {
                logWarning("Gemini Live circuit opened for 60s after repeated startup failures")
            }
        }
        isAnthropicSession = false
        isGeminiLiveSession = false
        let fallback = wasGeminiLive ? "Recorded Gemini" : "local SpeechAnalyzer"
        logWarning("Cloud Live startup failed while capture remains active; \(fallback) will run only after release: \(error.localizedDescription)")
        let effects = advance(.liveFailed(
            sessionID: sessionID,
            reason: error.localizedDescription
        ))
        dispatchResolutionEffects(effects, sessionID: sessionID)
    }

    /// Non-nil when the capture-to-Live queue dropped audio, so the Live text
    /// would be missing words that the sealed WAV still has.
    private func liveAudioLossDescription() -> String? {
        let diagnostics = recorder.streamingBufferDiagnostics()
        guard diagnostics.droppedChunks > 0 else { return nil }
        return LiveOpeningAudioLost(
            dropped: diagnostics.droppedChunks,
            published: diagnostics.publishedChunks
        ).localizedDescription
    }

    private func stopDuringStartIfPossible() {
        guard phase == .starting else { return }
        guard let sessionID = activeSessionID else { return }
        guard recorder.isRecording else {
            cancelCurrentSession(reason: .user)
            return
        }
        _ = advance(.captureStarted(sessionID: sessionID))
        stopRecording()
    }

    private func startEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape key
                self?.cancelCurrentSession(reason: .escapeKey)
            }
        }
    }

    private func stopEscapeMonitor() {
        if let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
    }

    func cancelRecording() {
        cancelCurrentSession(reason: .user)
    }

    /// Cancel the current logical session from any non-idle state. The reducer
    /// invalidates identity first; adapters are then stopped and stale async
    /// completions cannot deliver or paste.
    private func cancelCurrentSession(reason: DictationCancellationReason) {
        guard let sessionID = activeSessionID else { return }
        let effects = advance(.cancelRequested(sessionID: sessionID, reason: reason))
        guard effects.contains(.finish(
            sessionID: sessionID,
            outcome: .cancelled(reason)
        )) else { return }

        stopEscapeMonitor()
        sessionTask?.cancel()
        sessionTask = nil
        cloudStartTask?.cancel()
        cloudStartTask = nil
        bufferForwardingTask?.cancel()
        bufferForwardingTask = nil
        releaseTailTask?.cancel()
        releaseTailTask = nil
        resolutionTask?.cancel()
        resolutionTask = nil
        transcribingFeedbackTask?.cancel()
        transcribingFeedbackTask = nil

        let recorderURL = recorder.stopAll()
        deleteTemporaryAudio(at: recorderURL)
        if retainedAudioURL != recorderURL {
            deleteTemporaryAudio(at: retainedAudioURL)
        }
        retainedAudioURL = nil
        if isAnthropicSession {
            AnthropicTranscriber.shared.cancel()
        }
        liveTranscriber?.cancel()
        liveTranscriber = nil
        if isStreamingSession {
            Task { @MainActor in
                _ = try? await LocalTranscriber.shared.stopStreaming()
            }
        }
        feedback.feedbackTranscribingStop()
        isActive = false
        isAnthropicSession = false
        isGeminiLiveSession = false
        isStreamingSession = false
        usesStreamingRecorder = false
        hideIndicator(sessionID: currentSessionID)
        currentSessionID = nil
        activeSessionID = nil
        logInfo("Dictation session cancelled (\(reason.rawValue))")
    }

    private var transcribingFeedbackTask: Task<Void, Never>?

    private func stopRecording() {
        guard phase == .recording,
              let sessionID = activeSessionID,
              isCurrentSession(sessionID) else { return }
        // Escape stays armed until the session finishes, so it can also cancel
        // Live finalization and the recorded/local fallback.
        let effects = advance(.releaseRequested(sessionID: sessionID))
        guard effects.contains(.sealCapture(sessionID: sessionID)) else { return }
        setIndicatorState(.transcribing)

        logInfo("Capturing 200ms release tail before finalization")
        releaseTailTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: Self.releaseTailDuration)
            } catch {
                return
            }

            guard let self,
                  self.phase == .transcribing,
                  self.isCurrentSession(sessionID) else { return }

            self.releaseTailTask = nil
            self.finishRecording(sessionID: sessionID)
        }
    }

    /// Stop the recorder only after the bounded release tail has elapsed, then
    /// dispatch to the selected transcription backend.
    private func finishRecording(sessionID: UUID) {
        guard phase == .transcribing, isCurrentSession(sessionID) else { return }

        let url = usesStreamingRecorder ? recorder.stopStreaming() : recorder.stop()
        retainedAudioURL = url
        isActive = false

        guard let url else {
            let effects = advance(.transcriptionFailed(
                sessionID: sessionID,
                reason: "Audio capture did not produce a file"
            ))
            dispatchResolutionEffects(effects, sessionID: sessionID)
            return
        }

        // Debounce feedback so healthy Live finalization remains perceptually instant.
        transcribingFeedbackTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            feedback.feedbackRecordingStopped()
            feedback.feedbackTranscribingStart()
        }

        resolutionTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let metrics = try await Task.detached(priority: .userInitiated) {
                    try analyzeRecordedSpeech(at: url)
                }.value
                guard self.isCurrentSession(sessionID), !Task.isCancelled else { return }
                let decision = classifyCapturedSpeech(metrics)
                // A streaming engine that already returned words heard speech, whatever the level.
                let engineHeardWords = !self.readout.liveText.isEmpty
                let hasSpeech = decision == .transcribe || engineHeardWords
                logInfo(
                    "Capture evidence: duration=\(String(format: "%.2f", metrics.duration))s "
                    + "peak=\(String(format: "%.1f", metrics.peakDecibels))dB "
                    + "voiced=\(String(format: "%.2f", metrics.voicedDuration))s "
                    + "live=\(self.readout.liveText.count)ch "
                    + "decision=\(hasSpeech ? "transcribe" : "discard")"
                )
                let effects = self.advance(.captureSealed(
                    sessionID: sessionID,
                    hasSpeech: hasSpeech
                ))
                self.dispatchResolutionEffects(effects, sessionID: sessionID)
            } catch {
                guard self.isCurrentSession(sessionID) else { return }
                let effects = self.advance(.transcriptionFailed(
                    sessionID: sessionID,
                    reason: "Could not inspect captured audio: \(error.localizedDescription)"
                ))
                self.dispatchResolutionEffects(effects, sessionID: sessionID)
            }
        }
    }

    private func transcribeRecordedAudio(fileURL: URL, sessionID: UUID) async {
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }
        do {
            let transcriptionStart = Date()

            // Get audio file size for metrics
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int) ?? 0
            logInfo("Starting transcription: \(fileURL.lastPathComponent) (\(fileSize / 1024)KB)")

            let text: String

            switch activeTranscriptionBackend {
            case .gemini where skipRecordedGemini:
                logInfo("Recorded Gemini already failed this session; using local SpeechAnalyzer")
                text = try await LocalTranscriber.shared.transcribe(audioURL: fileURL)
            case .gemini:
                do {
                    logInfo("Using Gemini 3.5 Transcribe (\(activeGeminiTranscriptionMode.title))")
                    text = try await transcribeGeminiBeforeDeadline(
                        audioURL: fileURL,
                        mode: activeGeminiTranscriptionMode,
                        timeout: .seconds(5)
                    )
                } catch {
                    try Task.checkCancellation()
                    logWarning("Gemini transcription failed; using local SpeechAnalyzer: \(error.localizedDescription)")
                    text = try await LocalTranscriber.shared.transcribe(audioURL: fileURL)
                }
            case .codex:
                do {
                    logInfo("Using Codex dictation (recorded)")
                    text = try await transcribeWithCodex(
                        audioURL: fileURL,
                        language: TranscriptionLanguage.load().code
                    )
                } catch {
                    try Task.checkCancellation()
                    logWarning("Codex transcription failed; using local SpeechAnalyzer: \(error.localizedDescription)")
                    text = try await LocalTranscriber.shared.transcribe(audioURL: fileURL)
                }
            case .local, .anthropic:
                // Anthropic reaches this path only as its documented local fallback.
                logInfo("Using local inference (SpeechAnalyzer)")
                text = try await LocalTranscriber.shared.transcribe(audioURL: fileURL)
            }

            let transcriptionTime = Date().timeIntervalSince(transcriptionStart)
            logInfo("Transcription complete in \(String(format: "%.2f", transcriptionTime))s (\(text.count) chars)")
            guard isCurrentSession(sessionID), !Task.isCancelled else { return }
            let effects = advance(.recordedTranscript(sessionID: sessionID, text: text))
            dispatchResolutionEffects(effects, sessionID: sessionID)

        } catch {
            guard isCurrentSession(sessionID), !Task.isCancelled else { return }
            let errorType = String(describing: type(of: error))
            logError("Transcription failed: \(error.localizedDescription) [type=\(errorType)]")
            let effects = advance(.transcriptionFailed(
                sessionID: sessionID,
                reason: error.localizedDescription
            ))
            dispatchResolutionEffects(effects, sessionID: sessionID)
        }
    }

    private func finalizeAnthropicTranscription(sessionID: UUID) async {
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }
        let start = Date()

        // Let every buffer already accepted by AudioRecorder reach the socket
        // before sending CloseStream.
        try? await bufferForwardingTask?.value
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }
        bufferForwardingTask = nil

        let text = await AnthropicTranscriber.shared.stopStreaming()
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }
        isAnthropicSession = false

        let elapsed = Date().timeIntervalSince(start)
        logInfo("Anthropic transcription finalized in \(String(format: "%.2f", elapsed))s (\(text.count) chars)")
        let effects: [DictationSessionEffect]
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            effects = advance(.liveFailed(
                sessionID: sessionID,
                reason: "Anthropic Live returned no final text"
            ))
        } else if let loss = liveAudioLossDescription() {
            logWarning("Anthropic Live text is incomplete; using the sealed recording: \(loss)")
            effects = advance(.liveFailed(sessionID: sessionID, reason: loss))
        } else {
            effects = advance(.liveTranscript(sessionID: sessionID, text: text))
        }
        dispatchResolutionEffects(effects, sessionID: sessionID)
    }

    /// Finalize Gemini's manual push-to-talk turn. Any transport, conversion,
    /// timeout, or empty-result failure hands the retained WAV to the existing
    /// prerecorded Gemini path, which in turn retains the local fallback.
    private func finalizeGeminiLiveTranscription(sessionID: UUID) async {
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }
        guard let live = liveTranscriber else {
            let effects = advance(.liveFailed(
                sessionID: sessionID,
                reason: "Gemini Live session was not available for finalization"
            ))
            dispatchResolutionEffects(effects, sessionID: sessionID)
            return
        }
        do {
            // AudioRecorder closes its AsyncStream only after its final accepted
            // buffer. Awaiting this task guarantees activityEnd cannot overtake it.
            try await bufferForwardingTask?.value
            guard isCurrentSession(sessionID), !Task.isCancelled else {
                live.cancel()
                return
            }
            bufferForwardingTask = nil

            // Live text missing opening audio is never worth waiting for.
            if let loss = liveAudioLossDescription() {
                live.cancel()
                liveTranscriber = nil
                isGeminiLiveSession = false
                logWarning("Gemini Live text would be incomplete; using recorded Gemini transcription: \(loss)")
                let effects = advance(.liveFailed(sessionID: sessionID, reason: loss))
                dispatchResolutionEffects(effects, sessionID: sessionID)
                return
            }

            let finalizationStart = Date()
            let outcome = await finishLiveWithRecordedHedge(
                live: live,
                audioURL: retainedAudioURL,
                mode: activeGeminiTranscriptionMode
            )
            live.cancel()
            guard isCurrentSession(sessionID), !Task.isCancelled else { return }
            isGeminiLiveSession = false
            liveTranscriber = nil
            let elapsed = String(format: "%.2f", Date().timeIntervalSince(finalizationStart))
            switch outcome {
            case .transcript(let text, let source):
                logInfo("Gemini \(source) transcript won finalization in \(elapsed)s (\(text.count) chars)")
                if !isCodexSession { armLiveStandby(mode: activeGeminiTranscriptionMode) }
                let effects = advance(.liveTranscript(sessionID: sessionID, text: text))
                dispatchResolutionEffects(effects, sessionID: sessionID)
            case .failed(let liveError, let recordedHedgeFailed):
                skipRecordedGemini = recordedHedgeFailed
                throw liveError
            }
        } catch {
            live.cancel()
            guard isCurrentSession(sessionID), !Task.isCancelled else { return }
            bufferForwardingTask?.cancel()
            bufferForwardingTask = nil
            liveTranscriber = nil
            isGeminiLiveSession = false
            logWarning("Gemini Live failed; using recorded Gemini transcription: \(error.localizedDescription)")
            let effects = advance(.liveFailed(
                sessionID: sessionID,
                reason: error.localizedDescription
            ))
            dispatchResolutionEffects(effects, sessionID: sessionID)
        }
    }

    private enum LiveFinalizationOutcome {
        case transcript(String, source: String)
        case failed(Error, recordedHedgeFailed: Bool)
    }

    private enum HedgeLeg {
        case live(Result<String, Error>)
        case recorded(Result<String, Error>?)
    }

    /// Live usually finalizes in ~0.35 s but sometimes stalls for seconds. If
    /// it has not answered after geminiLiveHedgeDelay, run the recorded Gemini
    /// route in parallel on the sealed WAV and take whichever text comes first.
    private func finishLiveWithRecordedHedge(
        live: any LiveDictationTranscriber,
        audioURL: URL?,
        mode: GeminiTranscriptionMode
    ) async -> LiveFinalizationOutcome {
        let codex = live is CodexLiveTranscriber
        return await withTaskGroup(of: HedgeLeg.self) { group in
            group.addTask { @MainActor in
                do {
                    return .live(.success(try await live.stopStreaming()))
                } catch {
                    return .live(.failure(error))
                }
            }
            group.addTask { @MainActor in
                guard let audioURL else { return .recorded(nil) }
                do {
                    try await Task.sleep(for: geminiLiveHedgeDelay)
                } catch {
                    return .recorded(nil)
                }
                logInfo("\(codex ? "Codex" : "Gemini") Live has not finalized; starting recorded hedge")
                do {
                    if codex {
                        return .recorded(.success(try await transcribeWithCodex(
                            audioURL: audioURL,
                            language: TranscriptionLanguage.load().code
                        )))
                    }
                    return .recorded(.success(try await transcribeGeminiBeforeDeadline(
                        audioURL: audioURL,
                        mode: mode,
                        timeout: .seconds(5)
                    )))
                } catch {
                    return .recorded(.failure(error))
                }
            }

            var liveError: Error?
            var recordedFailed = false
            var recordedFinished = false
            for await leg in group {
                switch leg {
                case .live(.success(let text)):
                    group.cancelAll()
                    return .transcript(text, source: "Live")
                case .live(.failure(let error)):
                    liveError = error
                case .recorded(.some(.success(let text))):
                    group.cancelAll()
                    return .transcript(text, source: "recorded hedge")
                case .recorded(.some(.failure(let error))):
                    logWarning("Recorded Gemini hedge failed: \(error.localizedDescription)")
                    recordedFailed = true
                    recordedFinished = true
                case .recorded(.none):
                    recordedFinished = true
                }
                // Live failed and the hedge cannot help any more: stop waiting.
                if liveError != nil, recordedFinished {
                    break
                }
            }
            group.cancelAll()
            return .failed(
                liveError ?? GeminiLiveTranscriptionError.finalTranscriptTimedOut,
                recordedHedgeFailed: recordedFailed
            )
        }
    }

    private func finalizeStreamingTranscription(sessionID: UUID) async {
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }
        do {
            let finalizationStart = Date()

            // Finalize streaming — should be near-instant since audio was processed in real-time
            let text = try await LocalTranscriber.shared.stopStreaming()
            guard isCurrentSession(sessionID), !Task.isCancelled else { return }

            let finalizationTime = Date().timeIntervalSince(finalizationStart)
            logInfo("Streaming finalization in \(String(format: "%.2f", finalizationTime))s (\(text.count) chars)")

            let effects = advance(.recordedTranscript(sessionID: sessionID, text: text))
            dispatchResolutionEffects(effects, sessionID: sessionID)

        } catch {
            guard isCurrentSession(sessionID), !Task.isCancelled else { return }
            logError("Streaming transcription failed: \(error.localizedDescription)")
            isStreamingSession = false
            guard let url = retainedAudioURL else {
                let effects = advance(.transcriptionFailed(
                    sessionID: sessionID,
                    reason: error.localizedDescription
                ))
                dispatchResolutionEffects(effects, sessionID: sessionID)
                return
            }
            logInfo("Falling back to file-based transcription")
            await transcribeRecordedAudio(fileURL: url, sessionID: sessionID)
        }
    }

    /// Interpret reducer effects that occur after capture is sealed. Capture
    /// start/stop remains in the input shell; provider selection and terminal
    /// cleanup are driven exclusively by these effects.
    private func dispatchResolutionEffects(
        _ effects: [DictationSessionEffect],
        sessionID: UUID
    ) {
        for effect in effects {
            switch effect {
            case .finalizeLive(let effectSessionID) where effectSessionID == sessionID:
                resolutionTask = Task { @MainActor [weak self] in
                    guard let self, self.isCurrentSession(sessionID) else { return }
                    if self.isAnthropicSession {
                        await self.finalizeAnthropicTranscription(sessionID: sessionID)
                    } else {
                        await self.finalizeGeminiLiveTranscription(sessionID: sessionID)
                    }
                }

            case .transcribeRecorded(let effectSessionID) where effectSessionID == sessionID:
                guard let url = retainedAudioURL else {
                    let terminal = advance(.transcriptionFailed(
                        sessionID: sessionID,
                        reason: "Sealed audio was unavailable for fallback"
                    ))
                    dispatchResolutionEffects(terminal, sessionID: sessionID)
                    continue
                }
                resolutionTask = Task { @MainActor [weak self] in
                    guard let self, self.isCurrentSession(sessionID) else { return }
                    if self.isStreamingSession {
                        await self.finalizeStreamingTranscription(sessionID: sessionID)
                    } else {
                        await self.transcribeRecordedAudio(fileURL: url, sessionID: sessionID)
                    }
                }

            case .deliver(let effectSessionID, let text) where effectSessionID == sessionID:
                resolutionTask = Task { @MainActor [weak self] in
                    await self?.deliverTranscript(text, sessionID: sessionID)
                }

            case .cancelLive(let effectSessionID) where effectSessionID == sessionID:
                bufferForwardingTask?.cancel()
                bufferForwardingTask = nil
                if isAnthropicSession {
                    AnthropicTranscriber.shared.cancel()
                }
                liveTranscriber?.cancel()
                liveTranscriber = nil

            case .cancelRecordedTranscription(let effectSessionID) where effectSessionID == sessionID:
                resolutionTask?.cancel()
                resolutionTask = nil

            case .discardAudio(let effectSessionID) where effectSessionID == sessionID:
                deleteTemporaryAudio(at: retainedAudioURL)
                retainedAudioURL = nil

            case .finish(let effectSessionID, let outcome) where effectSessionID == sessionID:
                finishSession(sessionID: sessionID, outcome: outcome)

            case .beginCapture, .beginLive, .sealCapture, .finalizeLive,
                 .transcribeRecorded, .deliver, .cancelLive,
                 .cancelRecordedTranscription, .discardAudio, .finish:
                break
            }
        }
    }

    private func deliverTranscript(_ text: String, sessionID: UUID) async {
        guard isCurrentSession(sessionID), !Task.isCancelled else { return }
        transcribingFeedbackTask?.cancel()
        transcribingFeedbackTask = nil
        feedback.feedbackTranscribingStop()

        let pasteboard = NSPasteboard.general
        // While an earlier delivery's restore is still waiting, the pasteboard
        // holds Eva's previous transcript; the user's clipboard is its snapshot.
        let originalClipboard: EvaPasteboardSnapshot
        if let pending = pendingClipboardRestore {
            pending.task.cancel()
            pendingClipboardRestore = nil
            originalClipboard = pending.changeCount == pasteboard.changeCount
                ? pending.snapshot
                : EvaPasteboardSnapshot.capture(from: pasteboard)
        } else {
            originalClipboard = EvaPasteboardSnapshot.capture(from: pasteboard)
        }
        let evaClipboardChangeCount = copyToClipboard(text, on: pasteboard)
        setIndicatorState(.success)

        logDebug("Attempting identity-gated paste to PID \(lastFrontmostPID)")
        let pasted = await pasteText(text)
        let hasTarget = pasted && focusedTextTargetExists()
        if hasTarget {
            // Cmd+V is on its way: the target app may read the pasteboard at
            // any point in the next few hundred milliseconds, whatever happens
            // to this session. Restore only after that window.
            scheduleClipboardRestore(originalClipboard, ifChangeCountIs: evaClipboardChangeCount)
        } else if !pasted {
            restoreClipboard(originalClipboard, ifChangeCountIs: evaClipboardChangeCount)
        }
        // With no text field to receive it, the transcript stays on the clipboard.
        guard pasted, isCurrentSession(sessionID), !Task.isCancelled else { return }
        history.addDelivered(text: text, appName: targetAppName, durationMs: recordedMilliseconds,
                             route: routeName, mode: activeGeminiTranscriptionMode.title.lowercased(),
                             language: TranscriptionLanguage.load().name, copiedOnly: !hasTarget)
        if hasTarget {
            logInfo("Paste completed")
        } else {
            logInfo("No text field focused; transcript left on the clipboard")
            readout.set(.copied)
        }
        feedback.feedbackSuccess()

        do {
            try await Task.sleep(nanoseconds: 100_000_000)
        } catch {
            return
        }
        guard isCurrentSession(sessionID) else { return }

        hideIndicator(sessionID: currentSessionID)
        let effects = advance(.deliveryCompleted(sessionID: sessionID))
        dispatchResolutionEffects(effects, sessionID: sessionID)
    }

    private func scheduleClipboardRestore(
        _ snapshot: EvaPasteboardSnapshot,
        ifChangeCountIs changeCount: Int
    ) {
        let id = UUID()
        let task = Task { @MainActor [weak self] in
            // Cancelled only when a newer delivery adopts this snapshot.
            do {
                try await Task.sleep(for: Self.clipboardRestoreDelay)
            } catch {
                return
            }
            guard let self, self.pendingClipboardRestore?.id == id else { return }
            self.pendingClipboardRestore = nil
            self.restoreClipboard(snapshot, ifChangeCountIs: changeCount)
        }
        pendingClipboardRestore = PendingClipboardRestore(
            id: id,
            snapshot: snapshot,
            changeCount: changeCount,
            task: task
        )
    }

    /// Restore immediately (used at shutdown so quitting never strands Eva's
    /// transcript on the clipboard).
    private func flushPendingClipboardRestore() {
        guard let pending = pendingClipboardRestore else { return }
        pending.task.cancel()
        pendingClipboardRestore = nil
        restoreClipboard(pending.snapshot, ifChangeCountIs: pending.changeCount)
    }

    private func restoreClipboard(
        _ snapshot: EvaPasteboardSnapshot,
        ifChangeCountIs changeCount: Int
    ) {
        if snapshot.restore(to: NSPasteboard.general, ifChangeCountIs: changeCount) {
            logDebug("Restored original clipboard transaction")
        } else {
            logDebug("Clipboard changed outside Eva; preserving newer contents")
        }
    }

    /// Quick focus capture - just gets the frontmost app and window info
    /// Used for notch mode and for knowing where to paste
    private func captureFocusContextQuick() {
        if let app = NSWorkspace.shared.frontmostApplication {
            lastFrontmostPID = app.processIdentifier
            logDebug("Captured frontmost app: \(app.localizedName ?? "unknown") (PID: \(lastFrontmostPID))")

            // Also capture the specific window ID and bounds for apps with multiple windows
            let (windowID, windowBounds) = getFrontmostWindowInfo(forPID: lastFrontmostPID)
            lastFrontmostWindowID = windowID
            lastFrontmostWindowBounds = windowBounds
            logDebug("Captured window ID: \(lastFrontmostWindowID), bounds: \(lastFrontmostWindowBounds)")
        } else {
            lastFrontmostPID = 0
            lastFrontmostWindowID = 0
            lastFrontmostWindowBounds = .zero
            logDebug("No frontmost app found")
        }
        focusedElement = nil
    }

    private func getFrontmostWindowInfo(forPID pid: pid_t) -> (CGWindowID, CGRect) {
        // Get list of windows for this app, ordered front to back
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return (0, .zero)
        }

        // Find the frontmost window belonging to this PID
        // Skip tiny windows (toolbars, menu bars, etc.) - a real window should be at least 100x100
        for windowInfo in windowList {
            guard let windowPID = windowInfo[kCGWindowOwnerPID as String] as? pid_t,
                  let windowID = windowInfo[kCGWindowNumber as String] as? CGWindowID,
                  windowPID == pid,
                  let boundsDict = windowInfo[kCGWindowBounds as String] as? [String: Any],
                  let x = boundsDict["X"] as? CGFloat,
                  let y = boundsDict["Y"] as? CGFloat,
                  let width = boundsDict["Width"] as? CGFloat,
                  let height = boundsDict["Height"] as? CGFloat else {
                continue
            }

            // Skip windows that are too small to be a main window (toolbars, popovers, etc.)
            if width < 100 || height < 100 {
                continue
            }

            // Return the first (frontmost) proper window for this app with its bounds
            let bounds = CGRect(x: x, y: y, width: width, height: height)
            return (windowID, bounds)
        }
        return (0, .zero)
    }

    // MARK: - History helpers, paste last, retry

    private var routeName: String {
        switch activeTranscriptionBackend {
        case .gemini: activeGeminiTranscriptionTransport == .live ? "gemini fast" : "gemini"
        case .local: "on device"
        case .anthropic: "claude"
        case .codex: "codex"
        }
    }

    private var targetAppName: String? {
        lastFrontmostPID == 0 ? nil : NSRunningApplication(processIdentifier: lastFrontmostPID)?.localizedName
    }

    private var recordedMilliseconds: Int {
        guard let start = readout.startedAt else { return 0 }
        return max(0, Int(((readout.releasedAt ?? Date()).timeIntervalSince(start)) * 1000))
    }

    /// False only when macOS reports no focused element, or one that cannot take text.
    private func focusedTextTargetExists() -> Bool {
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused, CFGetTypeID(element) == AXUIElementGetTypeID() else { return false }
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(element as! AXUIElement, kAXRoleAttribute as CFString, &role)
        let nonText: Set<String> = ["AXList", "AXOutline", "AXTable", "AXBrowser", "AXImage", "AXButton", "AXWindow", "AXMenuBar"]
        return !nonText.contains((role as? String) ?? "")
    }

    /// Paste text outside a dictation (paste last, retry). Returns true when it only reached the clipboard.
    private func pasteOutsideSession(_ text: String, fromPanel: Bool) async -> Bool {
        if fromPanel {
            NotificationCenter.default.post(name: .evaClosePopover, object: nil)
            try? await Task.sleep(for: .milliseconds(160))
        }
        // A shortcut fires while its modifiers are still down; Cmd+V would arrive as Ctrl+Opt+Cmd+V.
        for _ in 0..<40 {
            let held = CGEventSource.flagsState(.combinedSessionState)
                .intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand])
            if held.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(25))
        }
        captureFocusContextQuick()
        let pasteboard = NSPasteboard.general
        let original: EvaPasteboardSnapshot
        if let pending = pendingClipboardRestore {
            pending.task.cancel()
            pendingClipboardRestore = nil
            original = pending.changeCount == pasteboard.changeCount ? pending.snapshot : EvaPasteboardSnapshot.capture(from: pasteboard)
        } else {
            original = EvaPasteboardSnapshot.capture(from: pasteboard)
        }
        let changeCount = copyToClipboard(text, on: pasteboard)
        let pasted = await pasteText(text)
        let hasTarget = pasted && focusedTextTargetExists()
        if hasTarget {
            scheduleClipboardRestore(original, ifChangeCountIs: changeCount)
        }
        return !hasTarget
    }

    /// Paste the newest successful transcript into the focused app.
    func pasteLast(fromPanel: Bool = false) {
        guard activeSessionID == nil else { return }
        guard let entry = history.lastSuccessful else {
            feedback.feedbackError()
            return
        }
        Task { @MainActor in
            let copiedOnly = await pasteOutsideSession(entry.text, fromPanel: fromPanel)
            readout.set(copiedOnly ? .copied : .pasted(seconds: 0))
            logInfo("Pasted last transcript (\(entry.text.count) chars)")
        }
    }

    /// Transcribe a kept failed recording again, then paste it.
    func retry(_ id: UUID? = nil, fromPanel: Bool = false) {
        guard activeSessionID == nil else { return }
        guard let entry = id.flatMap({ id in history.entries.first { $0.id == id } }) ?? history.newestFailed,
              let url = history.audioURL(for: entry) else {
            feedback.feedbackError()
            return
        }
        Task { @MainActor in
            readout.set(.writing)
            do {
                let text = try await retranscribe(url)
                guard !text.isEmpty else { throw RetryProducedNothing() }
                let copiedOnly = await pasteOutsideSession(text, fromPanel: fromPanel)
                history.markRetried(entry.id, text: text, copiedOnly: copiedOnly)
                readout.set(copiedOnly ? .copied : .pasted(seconds: readout.secondsSinceRelease))
                feedback.feedbackSuccess()
                logInfo("Retry succeeded (\(text.count) chars)")
            } catch {
                logWarning("Retry failed: \(error.localizedDescription)")
                readout.set(.failed)
                feedback.feedbackError()
            }
        }
    }

    private struct RetryProducedNothing: Error {}

    private func retranscribe(_ url: URL) async throws -> String {
        let language = TranscriptionLanguage.load()
        switch TranscriptionChoice.load() {
        case .geminiFast, .geminiRecorded:
            if let text = try? await transcribeGeminiBeforeDeadline(audioURL: url, mode: loadGeminiTranscriptionMode(), timeout: .seconds(20)),
               !text.isEmpty { return text }
        case .codex:
            if let text = try? await transcribeWithCodex(audioURL: url, language: language.code), !text.isEmpty { return text }
        case .onDevice, .claude:
            break
        }
        return try await LocalTranscriber.shared.transcribe(audioURL: url)
    }

    /// Clipboard managers skip items marked transient (nspasteboard.org), so
    /// every dictation does not land in the user's clipboard history.
    private static let transientPasteboardType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    private func copyToClipboard(_ text: String, on pasteboard: NSPasteboard) -> Int {
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: Self.transientPasteboardType)
        pasteboard.writeObjects([item])
        return pasteboard.changeCount
    }

    private func pasteText(_ text: String) async -> Bool {
        // Always use Cmd+V - it's the most reliable method across all apps
        // AXUIElementSetAttributeValue with kAXValueAttribute doesn't work for Terminal,
        // Electron apps, and many other text inputs even when it returns .success
        logDebug("Using Cmd+V paste to app PID: \(lastFrontmostPID)")
        let frontmostPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if frontmostPID != lastFrontmostPID {
            activateLastApp()

            // Activation is asynchronous. Pay this cost only when the user
            // actually changed apps while recording; the non-activating Eva
            // indicator normally leaves the captured app focused.
            do {
                try await Task.sleep(for: .milliseconds(80))
            } catch {
                return false
            }
        } else {
            logDebug("Target app is already frontmost; skipping activation delay")
        }

        guard !Task.isCancelled else { return false }
        sendCommandV()
        logDebug("Cmd+V sent")
        return true
    }

    private func activateLastApp() {
        guard lastFrontmostPID != 0,
              let app = NSRunningApplication(processIdentifier: lastFrontmostPID) else {
            logDebug("activateLastApp: No saved PID or app not found")
            return
        }
        logDebug("Activating app: \(app.localizedName ?? "unknown") (PID: \(lastFrontmostPID), windowID: \(lastFrontmostWindowID), bounds: \(lastFrontmostWindowBounds))")

        // First activate the app
        app.activate(options: [.activateAllWindows])

        // Then ask the XPC helper to raise the specific window. This is
        // intentionally asynchronous so an overloaded or restarting helper
        // cannot freeze Eva's main thread.
        if lastFrontmostWindowBounds != .zero {
            HelperConnection.shared.raiseWindow(forPID: lastFrontmostPID, bounds: lastFrontmostWindowBounds) { success in
                logDebug("Raise window result: \(success)")
            }
        }
    }

    private func sendCommandV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9

        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: vKey, keyDown: false)
        keyUp?.flags = .maskCommand

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    private func showError(_ message: String) {
        logError("RecordingCoordinator: \(message)")
        feedback.feedbackError()
        if currentSessionID == nil {
            currentSessionID = showIndicator()
        }
        flashIndicatorError()
    }

    private func deleteTemporaryAudio(at url: URL?) {
        guard let url else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            if (error as NSError).code != NSFileNoSuchFileError {
                logWarning("Could not remove temporary audio file: \(error.localizedDescription)")
            }
        }
    }

    private func finishSession(
        sessionID: UUID,
        outcome: DictationTerminalOutcome
    ) {
        guard activeSessionID == sessionID else {
            logDebug("Ignoring terminal outcome from stale dictation session")
            return
        }

        transcribingFeedbackTask?.cancel()
        transcribingFeedbackTask = nil
        feedback.feedbackTranscribingStop()

        switch outcome {
        case .silence:
            logInfo("Silent/accidental recording discarded locally")
            readout.set(.nothingHeard)
            hideIndicator(sessionID: currentSessionID)
        case .failed(let reason):
            if let url = retainedAudioURL,
               history.addFailed(audioAt: url, appName: targetAppName, durationMs: recordedMilliseconds,
                                 route: routeName, mode: activeGeminiTranscriptionMode.title.lowercased(),
                                 language: TranscriptionLanguage.load().name, reason: reason) {
                retainedAudioURL = nil
                logInfo("Failed recording kept for retry")
            }
            showError(reason)
        case .delivered:
            hideIndicator(sessionID: currentSessionID)
        case .cancelled(let reason):
            logInfo("Dictation session finished as cancelled (\(reason.rawValue))")
            readout.set(.cancelled)
            hideIndicator(sessionID: currentSessionID)
        }

        stopEscapeMonitor()
        sessionTask = nil
        bufferForwardingTask?.cancel()
        bufferForwardingTask = nil
        cloudStartTask?.cancel()
        cloudStartTask = nil
        releaseTailTask?.cancel()
        releaseTailTask = nil
        resolutionTask = nil
        if isAnthropicSession {
            AnthropicTranscriber.shared.cancel()
        }
        liveTranscriber?.cancel()
        liveTranscriber = nil
        // A failure can end the session while the microphone is still open.
        if recorder.isRecording {
            let recorderURL = recorder.stopAll()
            if recorderURL != retainedAudioURL {
                deleteTemporaryAudio(at: recorderURL)
            }
        }
        deleteTemporaryAudio(at: retainedAudioURL)
        retainedAudioURL = nil
        isActive = false
        isStreamingSession = false
        isAnthropicSession = false
        isGeminiLiveSession = false
        usesStreamingRecorder = false
        skipRecordedGemini = false
        activeTranscriptionBackend = .local
        activeGeminiTranscriptionMode = .regular
        activeGeminiTranscriptionTransport = .live
        phase = .idle
        currentSessionID = nil
        activeSessionID = nil
    }

    func shutdown() {
        if activeSessionID != nil {
            cancelCurrentSession(reason: .shutdown)
            return
        }
        stopEscapeMonitor()
        sessionTask?.cancel()
        sessionTask = nil
        cloudStartTask?.cancel()
        cloudStartTask = nil
        bufferForwardingTask?.cancel()
        bufferForwardingTask = nil
        releaseTailTask?.cancel()
        releaseTailTask = nil
        resolutionTask?.cancel()
        resolutionTask = nil
        transcribingFeedbackTask?.cancel()
        transcribingFeedbackTask = nil
        let url = recorder.stopAll()
        deleteTemporaryAudio(at: url)
        deleteTemporaryAudio(at: retainedAudioURL)
        retainedAudioURL = nil
        AnthropicTranscriber.shared.cancel()
        liveTranscriber?.cancel()
        liveTranscriber = nil
        flushPendingClipboardRestore()
        feedback.feedbackTranscribingStop()
        hideIndicator(sessionID: currentSessionID)
        currentSessionID = nil
        activeSessionID = nil
        dictationState = .idle
        isActive = false
        phase = .idle
    }
}

/// The capture-to-Live queue overflowed, so Live text would miss words.
struct LiveOpeningAudioLost: LocalizedError {
    let dropped: Int
    let published: Int

    var errorDescription: String? {
        "Live audio queue dropped \(dropped) of \(published) chunks"
    }
}
