//
//  main.swift (gemini-live-standby-smoke)
//
//  PURPOSE: Exercise the app's own Live path against the real API: token store
//           prefetch, prepare() as standby, an idle wait, then begin/feed/stop.
//  IN: 16 kHz mono Int16 PCM file, mode, STANDBY_IDLE seconds (default 10).
//

@preconcurrency import AVFoundation
import Foundation

@main
struct GeminiLiveStandbySmoke {
    @MainActor
    static func main() async throws {
        let args = CommandLine.arguments
        let pcm = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        let mode: GeminiTranscriptionMode = args.count > 2 && args[2] == "smart" ? .smart : .regular
        let idle = ProcessInfo.processInfo.environment["STANDBY_IDLE"].flatMap(Int.init) ?? 10
        guard let credential = try? loadGeminiCredential() else {
            print("No GEMINI_API_KEY"); exit(2)
        }
        let clock = ContinuousClock()
        let t0 = clock.now
        func ms() -> Int { Int((clock.now - t0) / .milliseconds(1)) }

        let store = GeminiLiveTokenStore.shared
        store.prefetch(credential: credential)
        let live = GeminiLiveTranscriber(credentialProvider: { credential })
        let prepareStart = ms()
        try await live.prepare(mode: mode)
        print("[\(ms()) ms] prepared (\(ms() - prepareStart) ms), state \(live.state)")

        try await Task.sleep(for: .seconds(idle))
        print("[\(ms()) ms] after \(idle) s standby, state \(live.state)")

        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        let beginStart = ms()
        try await live.begin(inputFormat: format)
        print("[\(ms()) ms] begin took \(ms() - beginStart) ms")

        let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let chunk = 1_600
        for offset in stride(from: 0, to: samples.count, by: chunk) {
            let n = min(chunk, samples.count - offset)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
            buffer.frameLength = AVAudioFrameCount(n)
            for i in 0..<n { buffer.floatChannelData![0][i] = Float(samples[offset + i]) / 32768 }
            try await live.feedBuffer(buffer)
            try await Task.sleep(for: .milliseconds(100))
        }
        let stopStart = ms()
        let text = try await live.stopStreaming()
        print("[\(ms()) ms] final in \(ms() - stopStart) ms: \(text)")

        // A second session should get the token the store refilled.
        let second = GeminiLiveTranscriber(credentialProvider: { credential })
        let secondStart = ms()
        try await second.prepare(mode: mode)
        print("[\(ms()) ms] second prepare with prefetched token: \(ms() - secondStart) ms")
        second.cancel()
        print("Standby smoke passed")
    }
}
