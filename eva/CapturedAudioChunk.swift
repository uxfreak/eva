@preconcurrency import AVFoundation
import AudioToolbox
import Foundation

/// An immutable, independently owned PCM snapshot from an AVAudioEngine tap.
///
/// AVAudioEngine owns and may reuse the buffer supplied to its tap callback. Crossing an
/// asynchronous boundary with that borrowed buffer would couple consumers to the callback's
/// lifetime. CapturedAudioChunk copies the complete AudioBufferList before it is published and is
/// therefore safe to pass between Eva's capture and transcription tasks.
final class CapturedAudioChunk: @unchecked Sendable {
    nonisolated(unsafe) let buffer: AVAudioPCMBuffer

    nonisolated init?(copying source: AVAudioPCMBuffer) {
        guard source.frameLength > 0,
              let copy = AVAudioPCMBuffer(
                pcmFormat: source.format,
                frameCapacity: source.frameLength
              ) else {
            return nil
        }

        copy.frameLength = source.frameLength
        let sourceBuffers = UnsafeMutableAudioBufferListPointer(
            UnsafeMutablePointer(mutating: source.audioBufferList)
        )
        let destinationBuffers = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        guard sourceBuffers.count == destinationBuffers.count else { return nil }

        for index in sourceBuffers.indices {
            let sourceBuffer = sourceBuffers[index]
            let destinationBuffer = destinationBuffers[index]
            guard sourceBuffer.mDataByteSize <= destinationBuffer.mDataByteSize,
                  let sourceData = sourceBuffer.mData,
                  let destinationData = destinationBuffer.mData else {
                return nil
            }
            memcpy(destinationData, sourceData, Int(sourceBuffer.mDataByteSize))
        }

        buffer = copy
    }
}
