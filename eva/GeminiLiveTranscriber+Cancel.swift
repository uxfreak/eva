//
//  GeminiLiveTranscriber+Cancel.swift
//  eva
//
//  PURPOSE: Cancel an in-flight Live session without returning speculative text.
//  PURE: No. Resolves pending waits and closes the transport.
//  IN: Any non-idle session state.
//  OUT: Idle, reusable transcriber.
//

extension GeminiLiveTranscriber {
    func cancel() {
        if state != .idle {
            failSession(.cancelled)
        }
        cleanupTransport(finalState: .idle)
    }
}
