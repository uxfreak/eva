//
//  GeminiLiveAudioEncoder+Encode.swift
//  eva
//
//  PURPOSE: Convert one microphone buffer into Gemini Live PCM bytes.
//  PURE: No. Advances AVAudioConverter state.
//  IN: One AVAudioPCMBuffer matching the configured input format.
//  OUT: Non-empty PCM16 bytes or a typed conversion error.
//

@preconcurrency import AVFoundation
import Foundation

extension GeminiLiveAudioEncoder {
    func encode(_ buffer: AVAudioPCMBuffer) throws -> Data {
        let pcmBuffer: AVAudioPCMBuffer

        if let converter {
            let ratio = targetFormat.sampleRate / buffer.format.sampleRate
            let frameCapacity = AVAudioFrameCount(
                // Headroom for frames the converter held back last call.
                max(1, ceil(Double(buffer.frameLength) * ratio) + 64)
            )
            guard let converted = AVAudioPCMBuffer(
                pcmFormat: targetFormat,
                frameCapacity: frameCapacity
            ) else {
                throw GeminiLiveTranscriptionError.invalidInputFormat
            }

            var conversionError: NSError?
            var suppliedInput = false
            let conversionStatus = converter.convert(
                to: converted,
                error: &conversionError
            ) { _, outputStatus in
                guard !suppliedInput else {
                    outputStatus.pointee = .noDataNow
                    return nil
                }
                suppliedInput = true
                outputStatus.pointee = .haveData
                return buffer
            }
            guard conversionError == nil,
                  conversionStatus != .error else {
                throw GeminiLiveTranscriptionError.invalidInputFormat
            }
            pcmBuffer = converted
        } else {
            pcmBuffer = buffer
        }

        // A resampler may legitimately hold every frame of a small buffer
        // until the next call; that is not a failure.
        guard pcmBuffer.frameLength > 0 else { return Data() }
        guard let channels = pcmBuffer.int16ChannelData else {
            throw GeminiLiveTranscriptionError.invalidInputFormat
        }
        return Data(bytes: channels[0], count: Int(pcmBuffer.frameLength) * 2)
    }
}
