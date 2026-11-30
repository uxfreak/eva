import AVFoundation
import Foundation
import Speech

private struct ContractFailure: Error, CustomStringConvertible {
    let description: String
}

private func require(_ condition: @autoclosure () -> Bool, _ message: String) throws {
    guard condition() else { throw ContractFailure(description: message) }
}

@main
struct AudioFileSealingContractTests {
    static func main() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("eva-audio-seal-contract-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 48_000,
            channels: 1,
            interleaved: false
        ), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096) else {
            throw ContractFailure(description: "Could not create PCM test fixtures")
        }
        buffer.frameLength = 4_096

        guard let channel = buffer.floatChannelData?[0] else {
            throw ContractFailure(description: "PCM fixture has no writable channel")
        }
        channel[0] = 0.25
        guard let capturedChunk = CapturedAudioChunk(copying: buffer) else {
            throw ContractFailure(description: "Could not copy the PCM fixture")
        }
        channel[0] = -0.75
        try require(
            capturedChunk.buffer.frameLength == buffer.frameLength,
            "Captured chunk did not preserve frame length"
        )
        try require(
            capturedChunk.buffer.format == buffer.format,
            "Captured chunk did not preserve PCM format"
        )
        try require(
            capturedChunk.buffer.floatChannelData?[0][0] == 0.25,
            "Captured chunk retained AVAudioEngine-owned sample storage"
        )

        let speechTranscriber = SpeechTranscriber(
            locale: Locale(identifier: "en_US"),
            preset: .progressiveTranscription
        )
        guard let speechFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [speechTranscriber]
        ) else {
            throw ContractFailure(description: "SpeechAnalyzer reported no compatible format")
        }
        let speechAdapter = try SpeechAnalyzerInputAdapter(
            inputFormat: format,
            analyzerFormat: speechFormat
        )
        let convertedInputs = try speechAdapter.convert(capturedChunk)
        let flushedInputs = try speechAdapter.flush()
        let analyzerInputs = convertedInputs + flushedInputs
        try require(!analyzerInputs.isEmpty, "Speech adapter produced no normalized input")
        if #available(macOS 27, *) {
            try require(
                analyzerInputs.allSatisfy { $0.bufferFormat == speechFormat },
                "Speech adapter did not use SpeechAnalyzer's preferred format"
            )
            try require(
                speechAdapter.implementationName == "AnalyzerInputConverter",
                "macOS 27 did not select the system Speech converter"
            )
            try require(
                !flushedInputs.isEmpty,
                "System Speech converter did not expose its retained tail through flush"
            )
        } else {
            try require(
                analyzerInputs.allSatisfy { $0.buffer.format == speechFormat },
                "Speech adapter did not use SpeechAnalyzer's preferred format"
            )
        }

        // Restore the zero-filled fixture expected by the speech metrics assertions below.
        channel[0] = 0

        var file: AVAudioFile? = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )
        let writer = SynchronizedAudioFileWriter(file: file!)
        file = nil

        // Model the AVAudioEngine tap retaining its writer wrapper after stop.
        let retainedTap = { writer.write(buffer) }
        retainedTap()

        let firstSeal = writer.seal()
        try require(!firstSeal.wasAlreadySealed, "First seal was not authoritative")
        try require(firstSeal.writeFailureDescription == nil, "PCM write failed before sealing")

        let secondSeal = writer.seal()
        try require(secondSeal.wasAlreadySealed, "Repeated seal was not idempotent")

        // A late callback must be inert and must not reopen or corrupt the WAV.
        retainedTap()

        let reader = try AVAudioFile(forReading: url)
        try require(reader.length == 4_096, "Sealed WAV header did not expose all frames")

        // Exercise the production analyzer through exact EOF. AVAudioFile throws nilError
        // if a caller performs one additional read after consuming the final WAV frame.
        let metrics = try analyzeRecordedSpeech(at: url)
        try require(
            abs(metrics.duration - (4_096.0 / 48_000.0)) < 0.000_001,
            "Analyzer did not consume the exact sealed WAV duration"
        )
        try require(metrics.peakDecibels < -100, "Zero-filled fixture was not classified as quiet")

        print("Audio file sealing contract tests passed")
    }
}
