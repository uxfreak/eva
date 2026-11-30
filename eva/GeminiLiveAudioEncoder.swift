//
//  GeminiLiveAudioEncoder.swift
//  eva
//
//  PURPOSE: Own stateful hardware-audio to 16 kHz mono PCM16 conversion.
//  DOES NOT OWN: Recording, WebSocket IO, or JSON encoding.
//  INPUTS: AVAudioPCMBuffer values in one stable hardware format.
//  OUTPUTS: Raw little-endian PCM16 bytes for Gemini Live.
//

@preconcurrency import AVFoundation
import Foundation

final class GeminiLiveAudioEncoder {
    let converter: AVAudioConverter?
    let targetFormat: AVAudioFormat

    init(inputFormat: AVAudioFormat) throws {
        guard inputFormat.sampleRate > 0,
              inputFormat.channelCount > 0,
              let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: 16_000,
                channels: 1,
                interleaved: true
              ) else {
            throw GeminiLiveTranscriptionError.invalidInputFormat
        }

        self.targetFormat = targetFormat
        if inputFormat.sampleRate == 16_000,
           inputFormat.channelCount == 1,
           inputFormat.commonFormat == .pcmFormatInt16 {
            converter = nil
        } else {
            guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
                throw GeminiLiveTranscriptionError.invalidInputFormat
            }
            self.converter = converter
        }
    }
}
