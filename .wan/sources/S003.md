//
//  SynchronizedAudioFileWriter.swift
//  eva
//
//  PURPOSE: Own one AVAudioFile across the real-time tap and deterministic stop boundary.
//  DOES NOT OWN: Recorder state, engine/tap lifecycle, output URL, or speech classification.
//  INPUTS: One AVAudioFile at initialization and PCM buffers while the writer is open.
//  OUTPUTS: An idempotent seal report containing any first write failure diagnostic.
//  INVARIANTS: seal() waits for in-flight writes and releases AVAudioFile before returning;
//              writes after sealing are inert; tap closure lifetime cannot extend file lifetime.
//  EFFECTS: Serializes file writes and closes the underlying writer.
//  TESTS: scripts/run-audio-file-sealing-contract-tests.sh
//

import AVFoundation
import Foundation

struct AudioFileSealReport: Equatable, Sendable {
    let wasAlreadySealed: Bool
    let writeFailureDescription: String?
}

final class SynchronizedAudioFileWriter: @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var firstWriteFailureDescription: String?

    init(file: AVAudioFile) {
        self.file = file
    }

    func write(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let file else { return }

        do {
            try file.write(from: buffer)
        } catch where firstWriteFailureDescription == nil {
            let error = error as NSError
            firstWriteFailureDescription = "\(error.domain) code=\(error.code): \(error.localizedDescription)"
        } catch {
            // The first diagnostic is authoritative; later callback failures do
            // not replace it or produce logging work on the real-time thread.
        }
    }

    func seal() -> AudioFileSealReport {
        lock.lock()
        defer { lock.unlock() }

        let wasAlreadySealed = file == nil
        file = nil
        return AudioFileSealReport(
            wasAlreadySealed: wasAlreadySealed,
            writeFailureDescription: firstWriteFailureDescription
        )
    }
}
