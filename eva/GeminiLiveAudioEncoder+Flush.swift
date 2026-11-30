//
//  GeminiLiveAudioEncoder+Flush.swift
//  eva
//
//  PURPOSE: Drain the stream converter's retained tail once capture has ended.
//  PURE: No. Ends AVAudioConverter state; call exactly once, after the last encode(_:).
//  IN: The encoder's single whole-stream converter.
//  OUT: Final little-endian PCM16 bytes (possibly empty) to send before activityEnd.
//

@preconcurrency import AVFoundation
import Foundation

extension GeminiLiveAudioEncoder {
    func flush() throws -> Data {
        guard let converter else { return Data() }

        var pcm = Data()
        while true {
            guard let converted = AVAudioPCMBuffer(
                pcmFormat: targetFormat,
                frameCapacity: 4_096
            ) else {
                throw GeminiLiveTranscriptionError.invalidInputFormat
            }

            var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                inputStatus.pointee = .endOfStream
                return nil
            }
            guard conversionError == nil,
                  status != .error else {
                throw GeminiLiveTranscriptionError.invalidInputFormat
            }
            if converted.frameLength > 0, let channels = converted.int16ChannelData {
                pcm.append(Data(bytes: channels[0], count: Int(converted.frameLength) * 2))
            }
            if status == .endOfStream || converted.frameLength == 0 {
                return pcm
            }
        }
    }
}
