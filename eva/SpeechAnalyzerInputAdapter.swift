@preconcurrency import AVFoundation
import Foundation
import Speech

enum SpeechAnalyzerInputAdapterError: LocalizedError {
    case unsupportedFormat
    case conversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "SpeechAnalyzer does not support the selected microphone format."
        case .conversionFailed(let message):
            return "Could not convert microphone audio for SpeechAnalyzer: \(message)"
        }
    }
}

/// Stateful adapter from Eva-owned capture chunks to SpeechAnalyzer's normalized input format.
/// One transcription task owns one adapter; callers must preserve chunk order.
final class SpeechAnalyzerInputAdapter: @unchecked Sendable {
    let analyzerFormat: AVAudioFormat
    let implementationName: String
    private let backend: any SpeechAnalyzerInputConverting

    nonisolated init(inputFormat: AVAudioFormat, analyzerFormat: AVAudioFormat) throws {
        guard inputFormat.sampleRate > 0,
              inputFormat.channelCount > 0,
              analyzerFormat.sampleRate > 0,
              analyzerFormat.channelCount > 0 else {
            throw SpeechAnalyzerInputAdapterError.unsupportedFormat
        }

        self.analyzerFormat = analyzerFormat
        if #available(macOS 27, *) {
            backend = MacOS27SpeechAnalyzerInputConverter(analyzerFormat: analyzerFormat)
            implementationName = "AnalyzerInputConverter"
        } else {
            backend = try LegacySpeechAnalyzerInputConverter(
                inputFormat: inputFormat,
                analyzerFormat: analyzerFormat
            )
            implementationName = "legacy AVAudioConverter"
        }
    }

    nonisolated func convert(_ chunk: CapturedAudioChunk) throws -> [AnalyzerInput] {
        try backend.convert(chunk)
    }

    /// Emit audio retained internally by a stateful converter. Call exactly once after the
    /// capture stream closes; omitting this can trim the end of the final spoken word.
    nonisolated func flush() throws -> [AnalyzerInput] {
        try backend.flush()
    }
}

private protocol SpeechAnalyzerInputConverting: Sendable {
    func convert(_ chunk: CapturedAudioChunk) throws -> [AnalyzerInput]
    func flush() throws -> [AnalyzerInput]
}

@available(macOS 27, *)
private final class MacOS27SpeechAnalyzerInputConverter: SpeechAnalyzerInputConverting, @unchecked Sendable {
    private let converter: AnalyzerInputConverter

    nonisolated init(analyzerFormat: AVAudioFormat) {
        converter = AnalyzerInputConverter(analyzerFormat: analyzerFormat)
    }

    nonisolated func convert(_ chunk: CapturedAudioChunk) throws -> [AnalyzerInput] {
        try converter.convert(chunk.buffer, at: nil)
    }

    nonisolated func flush() throws -> [AnalyzerInput] {
        try converter.flush()
    }
}

private final class LegacySpeechAnalyzerInputConverter: SpeechAnalyzerInputConverting, @unchecked Sendable {
    private let analyzerFormat: AVAudioFormat
    private let converter: AVAudioConverter?

    nonisolated init(inputFormat: AVAudioFormat, analyzerFormat: AVAudioFormat) throws {
        self.analyzerFormat = analyzerFormat
        if inputFormat == analyzerFormat {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: inputFormat, to: analyzerFormat) else {
                throw SpeechAnalyzerInputAdapterError.unsupportedFormat
            }
            self.converter = converter
        }
    }

    nonisolated func convert(_ chunk: CapturedAudioChunk) throws -> [AnalyzerInput] {
        guard let converter else {
            return [AnalyzerInput(buffer: chunk.buffer)]
        }

        let ratio = analyzerFormat.sampleRate / chunk.buffer.format.sampleRate
        let frameCapacity = AVAudioFrameCount(
            max(1, ceil(Double(chunk.buffer.frameLength) * ratio) + 1)
        )
        guard let converted = AVAudioPCMBuffer(
            pcmFormat: analyzerFormat,
            frameCapacity: frameCapacity
        ) else {
            throw SpeechAnalyzerInputAdapterError.unsupportedFormat
        }

        var conversionError: NSError?
        var suppliedInput = false
        let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
            guard !suppliedInput else {
                inputStatus.pointee = .noDataNow
                return nil
            }
            suppliedInput = true
            inputStatus.pointee = .haveData
            return chunk.buffer
        }

        if let conversionError {
            throw SpeechAnalyzerInputAdapterError.conversionFailed(
                conversionError.localizedDescription
            )
        }
        guard status != .error else {
            throw SpeechAnalyzerInputAdapterError.conversionFailed("AVAudioConverter returned an error")
        }
        guard converted.frameLength > 0 else { return [] }
        return [AnalyzerInput(buffer: converted)]
    }

    /// Drain the resampler's retained tail with .endOfStream. Without this the last few
    /// milliseconds of the final word stay inside AVAudioConverter and never reach SpeechAnalyzer.
    nonisolated func flush() throws -> [AnalyzerInput] {
        guard let converter else { return [] }

        var inputs: [AnalyzerInput] = []
        while true {
            guard let converted = AVAudioPCMBuffer(
                pcmFormat: analyzerFormat,
                frameCapacity: 4_096
            ) else {
                throw SpeechAnalyzerInputAdapterError.unsupportedFormat
            }

            var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                inputStatus.pointee = .endOfStream
                return nil
            }

            if let conversionError {
                throw SpeechAnalyzerInputAdapterError.conversionFailed(
                    conversionError.localizedDescription
                )
            }
            guard status != .error else {
                throw SpeechAnalyzerInputAdapterError.conversionFailed("AVAudioConverter returned an error")
            }
            if converted.frameLength > 0 {
                inputs.append(AnalyzerInput(buffer: converted))
            }
            if status == .endOfStream || converted.frameLength == 0 {
                return inputs
            }
        }
    }
}
