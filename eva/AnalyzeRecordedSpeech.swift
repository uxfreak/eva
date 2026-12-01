//
//  AnalyzeRecordedSpeech.swift
//  eva
//
//  PURPOSE: Measure duration, peak energy, and sustained voice-like energy in a sealed audio file.
//  PURE: No. Reads one immutable audio file; performs no mutation or network work.
//  INPUTS: URL of a WAV after AudioRecorder has removed its tap and closed the file.
//  OUTPUTS: CapturedSpeechMetrics for classifyCapturedSpeech(_:).
//  INVARIANTS: Never reads a live file; all channels contribute; never asks AVAudioFile to read past EOF;
//  malformed audio throws to the caller.
//

import AVFoundation
import Foundation

nonisolated func analyzeRecordedSpeech(at url: URL) throws -> CapturedSpeechMetrics {
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    guard format.sampleRate > 0 else {
        return CapturedSpeechMetrics(duration: 0, peakDecibels: -120, voicedDuration: 0)
    }

    let frameCapacity: AVAudioFrameCount = 1024
    guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCapacity) else {
        return CapturedSpeechMetrics(duration: 0, peakDecibels: -120, voicedDuration: 0)
    }

    var totalFrames: AVAudioFramePosition = 0
    var voicedFrames: AVAudioFramePosition = 0
    var windows: [(decibels: Double, frames: Int)] = []
    var peakAmplitude: Float = 0

    // AVAudioFile throws an opaque Foundation nilError when a WAV reader is asked for one
    // more chunk after framePosition reaches length. Bound every request by the known frame
    // count so normal EOF cannot be misclassified as a corrupt capture.
    while file.framePosition < file.length {
        let remainingFrames = file.length - file.framePosition
        let requestedFrames = AVAudioFrameCount(
            min(AVAudioFramePosition(frameCapacity), remainingFrames)
        )
        try file.read(into: buffer, frameCount: requestedFrames)
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { break }
        totalFrames += AVAudioFramePosition(frameLength)

        guard let channels = buffer.floatChannelData else { continue }
        let channelCount = Int(format.channelCount)
        var sumSquares: Double = 0
        var sampleCount = 0

        for channelIndex in 0..<channelCount {
            let samples = channels[channelIndex]
            for frameIndex in 0..<frameLength {
                let sample = samples[frameIndex]
                peakAmplitude = max(peakAmplitude, abs(sample))
                sumSquares += Double(sample * sample)
                sampleCount += 1
            }
        }

        guard sampleCount > 0 else { continue }
        let rms = sqrt(sumSquares / Double(sampleCount))
        let rmsDecibels = 20 * log10(max(rms, 0.000_001))
        windows.append((rmsDecibels, frameLength))
    }

    // Voice is energy well above this recording's own background, so a quiet microphone still
    // counts soft speech (1 Dec 2026: a level drop to -38 dB peaks made every take "silent").
    // Loud windows (-45 dB and up) always count, as before.
    let sorted = windows.map(\.decibels).sorted()
    let floor = sorted.isEmpty ? -120 : sorted[sorted.count / 10]
    let relative = max(floor + 15, -62)
    for window in windows where window.decibels >= -45 || window.decibels >= relative {
        voicedFrames += AVAudioFramePosition(window.frames)
    }

    let duration = Double(totalFrames) / format.sampleRate
    let voicedDuration = Double(voicedFrames) / format.sampleRate
    let peakDecibels = 20 * log10(max(Double(peakAmplitude), 0.000_001))
    return CapturedSpeechMetrics(
        duration: duration,
        peakDecibels: peakDecibels,
        voicedDuration: voicedDuration
    )
}
