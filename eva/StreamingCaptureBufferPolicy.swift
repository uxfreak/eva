//
//  StreamingCaptureBufferPolicy.swift
//  eva
//
//  PURPOSE: Define the bounded, ordered audio queue used while a Live
//           transcription transport is becoming ready.
//  PURE: Yes. This file must remain free of capture and network effects.
//  INVARIANT: A normal Gemini Live connection must not discard the beginning
//             of a push-to-talk recording before sends are accepted.
//

import Foundation

nonisolated enum StreamingCaptureBufferPolicy {
    /// Siri Remote capture currently delivers roughly 50–60 chunks per second.
    /// 640 chunks therefore retains at least ten seconds at a conservative
    /// 64-chunk/second rate, while keeping the queue memory-bounded.
    static let maximumPendingChunks = 640

    static func chunksRequired(
        connectionDelay: TimeInterval,
        chunksPerSecond: Double
    ) -> Int {
        guard connectionDelay > 0, chunksPerSecond > 0 else { return 0 }
        return Int((connectionDelay * chunksPerSecond).rounded(.up))
    }

    static func preservesOpeningAudio(
        connectionDelay: TimeInterval,
        chunksPerSecond: Double
    ) -> Bool {
        chunksRequired(
            connectionDelay: connectionDelay,
            chunksPerSecond: chunksPerSecond
        ) <= maximumPendingChunks
    }
}

struct StreamingCaptureBufferDiagnostics: Equatable {
    let publishedChunks: Int
    let droppedChunks: Int
}
