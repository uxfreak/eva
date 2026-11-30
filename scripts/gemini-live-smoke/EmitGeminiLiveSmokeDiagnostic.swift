import Foundation

private let smokeStart = ContinuousClock.now

/// Progress line prefixed with milliseconds since the first diagnostic, so
/// startup phases (token, WebSocket open, setup) can be timed.
func emitGeminiLiveSmokeDiagnostic(_ message: String) {
    let elapsed = smokeStart.duration(to: .now).components
    let milliseconds = elapsed.seconds * 1_000 + elapsed.attoseconds / 1_000_000_000_000_000
    FileHandle.standardError.write(Data("[+\(milliseconds) ms] \(message)\n".utf8))
}
