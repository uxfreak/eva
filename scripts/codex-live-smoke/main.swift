//
//  main.swift (codex-live-smoke)
//  PURPOSE: Run the app's CodexLiveTranscriber against the real stream with a 16 kHz PCM clip,
//           paced in real time; print each partial with its time and the final.
//
@preconcurrency import AVFoundation
import Foundation

@main
struct CodexLiveSmoke {
    @MainActor
    static func main() async throws {
        let pcm = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let clock = ContinuousClock()
        let t0 = clock.now
        func ms() -> Int { Int((clock.now - t0) / .milliseconds(1)) }
        let live = CodexLiveTranscriber()
        var lastPartial = ""
        live.onInterim = { text in
            if text != lastPartial { print("[\(ms()) ms] partial: \(text)"); lastPartial = text }
        }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        try await live.startStreaming(inputFormat: format, mode: .regular, languageCode: "")
        print("[\(ms()) ms] started")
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
        let stop = ms()
        print("[\(stop) ms] audio ended")
        let text = try await live.stopStreaming()
        print("[\(ms()) ms] final after \(ms() - stop) ms: \(text)")
    }
}
