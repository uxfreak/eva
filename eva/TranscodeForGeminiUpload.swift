//
//  TranscodeForGeminiUpload.swift
//  eva
//
//  PURPOSE: Shrink a sealed hardware-format WAV (often 48 kHz Float32, ~190 KB/s) to a
//  16 kHz mono Int16 WAV (~32 KB/s) so prerecorded Gemini fits Eva's five-second budget.
//  PURE: No. Reads one file and writes one new file; touches nothing else.
//  IN: A readable source audio file and a destination URL that does not hold caller data.
//  OUT: A closed 16 kHz / 1 ch / Int16 interleaved WAV at the destination, or a thrown error.
//  INVARIANTS: The source is never modified. One AVAudioConverter serves the whole file and is
//  drained with .endOfStream, so resampler-held tail audio is written, not trimmed.
//

@preconcurrency import AVFoundation
import Foundation

enum GeminiUploadTranscodeError: LocalizedError {
    case unsupportedFormat
    case conversionFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "The recorded audio format cannot be converted for Gemini upload."
        case .conversionFailed(let message):
            return "Could not convert recorded audio for Gemini upload: \(message)"
        }
    }
}

nonisolated func transcodeForGeminiUpload(from sourceURL: URL, to destinationURL: URL) throws {
    let source = try AVAudioFile(forReading: sourceURL)
    let inputFormat = source.processingFormat
    guard inputFormat.sampleRate > 0,
          inputFormat.channelCount > 0,
          let outputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
          ),
          let converter = AVAudioConverter(from: inputFormat, to: outputFormat) else {
        throw GeminiUploadTranscodeError.unsupportedFormat
    }
    converter.downmix = true

    let destination = try AVAudioFile(
        forWriting: destinationURL,
        settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ],
        commonFormat: .pcmFormatInt16,
        interleaved: true
    )
    defer { destination.close() }

    let inputCapacity: AVAudioFrameCount = 8_192
    let outputCapacity = AVAudioFrameCount(
        ceil(Double(inputCapacity) * outputFormat.sampleRate / inputFormat.sampleRate)
    ) + 64
    guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: inputCapacity),
          let outputBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: outputCapacity) else {
        throw GeminiUploadTranscodeError.unsupportedFormat
    }

    var reachedEnd = false
    var readError: Error?
    while true {
        outputBuffer.frameLength = 0
        var conversionError: NSError?
        let status = converter.convert(to: outputBuffer, error: &conversionError) { _, inputStatus in
            guard !reachedEnd, source.framePosition < source.length else {
                reachedEnd = true
                inputStatus.pointee = .endOfStream
                return nil
            }
            do {
                try source.read(into: inputBuffer, frameCount: inputCapacity)
            } catch {
                readError = error
                reachedEnd = true
                inputStatus.pointee = .endOfStream
                return nil
            }
            guard inputBuffer.frameLength > 0 else {
                reachedEnd = true
                inputStatus.pointee = .endOfStream
                return nil
            }
            inputStatus.pointee = .haveData
            return inputBuffer
        }

        if let readError {
            throw GeminiUploadTranscodeError.conversionFailed(readError.localizedDescription)
        }
        if let conversionError {
            throw GeminiUploadTranscodeError.conversionFailed(conversionError.localizedDescription)
        }
        guard status != .error else {
            throw GeminiUploadTranscodeError.conversionFailed("AVAudioConverter returned an error")
        }
        if outputBuffer.frameLength > 0 {
            try destination.write(from: outputBuffer)
        }
        if status == .endOfStream || (status == .inputRanDry && reachedEnd) {
            break
        }
    }
}
