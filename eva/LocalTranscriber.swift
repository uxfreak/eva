//
//  LocalTranscriber.swift
//  eva
//
//  On-device transcription using Apple SpeechAnalyzer (macOS 26+)
//

import AVFoundation
import Foundation
import Speech

enum LocalTranscriberError: LocalizedError {
    case transcriptionFailed(String)
    case noAudioData

    var errorDescription: String? {
        switch self {
        case .transcriptionFailed(let message):
            return "Transcription failed: \(message)"
        case .noAudioData:
            return "No audio data to transcribe"
        }
    }
}

@MainActor
final class LocalTranscriber {
    static let shared = LocalTranscriber()

    /// Retained to keep the speech model loaded in memory (processLifetime retention)
    private var warmAnalyzer: SpeechAnalyzer?

    // Streaming state
    private var streamingAnalyzer: SpeechAnalyzer?
    private var streamingTranscriber: SpeechTranscriber?
    private var resultsTask: Task<String, Error>?

    private init() {}

    /// Release optional process-lifetime warm state when the system is under
    /// pressure. Active analyzers are intentionally left alone so an in-flight
    /// transcription can finish.
    func releaseWarmResources(reason: String) {
        guard warmAnalyzer != nil else { return }
        warmAnalyzer = nil
        logWarning("SpeechAnalyzer warm resources released: \(reason)")
    }

    // MARK: - Warm-Up

    /// Pre-warm the SpeechAnalyzer pipeline at app launch.
    /// Loads the model and compiles for the Neural Engine so the first
    /// transcription has no cold start delay.
    nonisolated func warmUp() async {
        await logInfo("SpeechAnalyzer warm-up: starting")
        let start = Date()

        let transcriber = SpeechTranscriber(
            locale: Locale(identifier: "en_US"),
            preset: .transcription
        )
        let options = SpeechAnalyzer.Options(
            priority: .userInitiated,
            modelRetention: .processLifetime
        )
        let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)

        let format = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [transcriber]
        )

        do {
            try await analyzer.prepareToAnalyze(in: format)

            let elapsed = Date().timeIntervalSince(start)
            await logInfo("SpeechAnalyzer warm-up: complete in \(String(format: "%.2f", elapsed))s")

            await MainActor.run {
                self.warmAnalyzer = analyzer
            }
        } catch {
            await logError("SpeechAnalyzer warm-up failed: \(error)")
        }
    }

    // MARK: - Streaming Transcription

    /// Start streaming transcription — call this when recording begins.
    /// AudioRecorder publishes owned PCM chunks. This adapter normalizes them to SpeechAnalyzer's
    /// preferred format before constructing AnalyzerInput; cloud transcription never enters Speech.
    nonisolated func startStreaming(bufferStream: AsyncStream<CapturedAudioChunk>, format: AVAudioFormat) async throws {
        await logInfo("Starting streaming transcription (SpeechAnalyzer)")

        let transcriber = SpeechTranscriber(
            locale: Locale(identifier: "en_US"),
            preset: .progressiveTranscription
        )
        let options = SpeechAnalyzer.Options(
            priority: .userInitiated,
            modelRetention: .processLifetime
        )
        let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)

        // Collect final results in background
        let resultsTask = Task<String, Error> {
            try await transcriber.results
                .reduce("") { str, result in
                    result.isFinal ? str + String(result.text.characters) : str
                }
        }

        guard let analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [transcriber]
        ) else {
            throw SpeechAnalyzerInputAdapterError.unsupportedFormat
        }
        let inputAdapter = try SpeechAnalyzerInputAdapter(
            inputFormat: format,
            analyzerFormat: analyzerFormat
        )
        let analyzerInputs = makeAnalyzerInputStream(
            from: bufferStream,
            adapter: inputAdapter
        )
        await logInfo(
            "SpeechAnalyzer: \(inputAdapter.implementationName) normalizing "
                + "\(format.sampleRate)Hz/\(format.channelCount)ch to "
                + "\(analyzerFormat.sampleRate)Hz/\(analyzerFormat.channelCount)ch"
        )

        try await analyzer.prepareToAnalyze(in: analyzerFormat)
        try await analyzer.start(inputSequence: analyzerInputs)

        await MainActor.run {
            self.streamingAnalyzer = analyzer
            self.streamingTranscriber = transcriber
            self.resultsTask = resultsTask
        }

        await logInfo("Streaming transcription started")
    }

    private nonisolated func makeAnalyzerInputStream(
        from chunks: AsyncStream<CapturedAudioChunk>,
        adapter: SpeechAnalyzerInputAdapter
    ) -> AsyncThrowingStream<AnalyzerInput, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(64)) { continuation in
            let conversionTask = Task {
                do {
                    for await chunk in chunks {
                        try Task.checkCancellation()
                        for input in try adapter.convert(chunk) {
                            continuation.yield(input)
                        }
                    }
                    for input in try adapter.flush() {
                        continuation.yield(input)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in conversionTask.cancel() }
        }
    }

    /// Stop streaming and return the final transcription text.
    /// Call this after AudioRecorder.stopStreaming() closes the buffer stream.
    nonisolated func stopStreaming() async throws -> String {
        await logInfo("Stopping streaming transcription")
        let start = Date()

        let (analyzer, resultsTask) = await MainActor.run {
            let a = self.streamingAnalyzer
            let t = self.resultsTask
            self.streamingAnalyzer = nil
            self.streamingTranscriber = nil
            self.resultsTask = nil
            return (a, t)
        }

        // Finalize — tells the analyzer no more input is coming
        try await analyzer?.finalizeAndFinishThroughEndOfInput()

        // Get the accumulated text (should be near-instant since audio was processed in real-time)
        let text = (try await resultsTask?.value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let elapsed = Date().timeIntervalSince(start)
        await logInfo("Streaming transcription finalized in \(String(format: "%.2f", elapsed))s (\(text.count) chars)")

        return text
    }

    // MARK: - File-Based Transcription

    nonisolated func transcribe(audioURL: URL) async throws -> String {
        await logInfo("Starting transcription (SpeechAnalyzer): \(audioURL.lastPathComponent)")

        do {
            let audioFile = try AVAudioFile(forReading: audioURL)

            let transcriber = SpeechTranscriber(
                locale: Locale(identifier: "en_US"),
                preset: .transcription
            )
            let options = SpeechAnalyzer.Options(
                priority: .userInitiated,
                modelRetention: .processLifetime
            )
            let analyzer = SpeechAnalyzer(modules: [transcriber], options: options)

            async let text = transcriber.results
                .reduce("") { str, result in str + String(result.text.characters) }

            if let lastSample = try await analyzer.analyzeSequence(from: audioFile) {
                try await analyzer.finalizeAndFinish(through: lastSample)
            } else {
                await analyzer.cancelAndFinishNow()
            }

            let result = try await text.trimmingCharacters(in: .whitespacesAndNewlines)

            await logInfo("Transcription complete (SpeechAnalyzer): \(result.count) chars")
            return result

        } catch let error as LocalTranscriberError {
            throw error
        } catch {
            await logError("Transcription error: \(error)")
            throw LocalTranscriberError.transcriptionFailed(error.localizedDescription)
        }
    }
}
