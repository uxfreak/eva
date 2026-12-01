//
//  FeedbackManager.swift
//  eva
//
//  Handles sound and haptic feedback for recording events
//

import AppKit
import AVFoundation

final class FeedbackManager {
    static let shared = FeedbackManager()

    private var startSound: NSSound?
    private var stopSound: NSSound?
    private var transcribingSound: NSSound?
    private var successSound: NSSound?
    private var errorSound: NSSound?

    private var transcribingTimer: Timer?
    private var isTranscribing = false

    /// Whether sound feedback is enabled (persisted in UserDefaults)
    var soundsEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: "soundsEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "soundsEnabled") }
    }

    private init() {
        // Default sounds to enabled if not set
        if UserDefaults.standard.object(forKey: "soundsEnabled") == nil {
            UserDefaults.standard.set(true, forKey: "soundsEnabled")
        }
        setupSounds()
    }

    // MARK: - Setup

    private func setupSounds() {
        // Use system sounds for a native feel
        startSound = NSSound(named: "Blow")         // Blow - airy whoosh, "listening now"
        stopSound = NSSound(named: "Morse")         // Morse - short beep, "got it"
        transcribingSound = NSSound(named: "Submarine")  // Submarine - sonar ping while processing
        successSound = NSSound(named: "Pop")        // Pop - satisfying "done" confirmation
        errorSound = NSSound(named: "Basso")        // Basso - classic error tone
    }

    // MARK: - Sound Feedback

    /// How long the start sound still has to play, so the speaker ducker can wait for it.
    var startSoundRemaining: TimeInterval {
        guard soundsEnabled, let sound = startSound, sound.isPlaying else { return 0 }
        return max(0, sound.duration - sound.currentTime)
    }

    func playStartSound() {
        guard soundsEnabled else { return }
        startSound?.stop()
        startSound?.play()
        logDebug("Playing start sound")
    }

    func playStopSound() {
        guard soundsEnabled else { return }
        stopSound?.stop()
        stopSound?.play()
        logDebug("Playing stop sound")
    }

    func playSuccessSound() {
        guard soundsEnabled else { return }
        successSound?.stop()
        successSound?.play()
        logDebug("Playing success sound")
    }

    func playErrorSound() {
        guard soundsEnabled else { return }
        errorSound?.stop()
        errorSound?.play()
        logDebug("Playing error sound")
    }

    func playTranscribingSound() {
        guard soundsEnabled else { return }
        transcribingSound?.stop()
        transcribingSound?.play()
        logDebug("Playing transcribing sound")
    }

    // MARK: - Haptic Feedback

    func performStartHaptic() {
        // Generic haptic - subtle feedback for recording start
        NSHapticFeedbackManager.defaultPerformer.perform(
            .generic,
            performanceTime: .now
        )
        logDebug("Performed start haptic")
    }

    func performStopHaptic() {
        // Alignment haptic - slightly stronger for stop
        NSHapticFeedbackManager.defaultPerformer.perform(
            .alignment,
            performanceTime: .now
        )
        logDebug("Performed stop haptic")
    }

    func performSuccessHaptic() {
        // Level change haptic - positive feedback
        NSHapticFeedbackManager.defaultPerformer.perform(
            .levelChange,
            performanceTime: .now
        )
        logDebug("Performed success haptic")
    }

    func performErrorHaptic() {
        // Double haptic for error - more noticeable
        NSHapticFeedbackManager.defaultPerformer.perform(
            .generic,
            performanceTime: .now
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            NSHapticFeedbackManager.defaultPerformer.perform(
                .generic,
                performanceTime: .now
            )
        }
        logDebug("Performed error haptic")
    }

    // MARK: - Combined Feedback

    func feedbackRecordingStarted() {
        playStartSound()
        performStartHaptic()
    }

    func feedbackRecordingStopped() {
        playStopSound()
        performStopHaptic()
    }

    func feedbackTranscribingStart() {
        isTranscribing = true
        playTranscribingSound()

        // Loop the transcribing sound every 1.5 seconds while processing
        transcribingTimer?.invalidate()
        transcribingTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self = self, self.isTranscribing else { return }
            self.playTranscribingSound()
        }
        logDebug("Started transcribing sound loop")
    }

    func feedbackTranscribingStop() {
        isTranscribing = false
        transcribingTimer?.invalidate()
        transcribingTimer = nil
        transcribingSound?.stop()
        logDebug("Stopped transcribing sound loop")
    }

    func feedbackSuccess() {
        playSuccessSound()
        performSuccessHaptic()
    }

    func feedbackError() {
        playErrorSound()
        performErrorHaptic()
    }
}
