import SwiftUI
import Combine
import AVFoundation

enum RecorderError: LocalizedError {
    case permissionDenied
    case cannotCreateFile
    case engineStartFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone permission was denied."
        case .cannotCreateFile:
            return "Could not create an audio file to record."
        case .engineStartFailed(let message):
            return "Audio engine failed to start: \(message)"
        }
    }
}

/// Audio recorder with two modes:
/// - Legacy: AVAudioEngine → sealed file → transcribe (file-based)
/// - Streaming: AVAudioEngine → buffer stream → real-time transcription
final class AudioRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    @Published private(set) var audioLevel: Float = 0.0  // 0.0 to 1.0

    // Every recording mode uses AVAudioEngine so Eva can select an input
    // device without changing the Mac's system default microphone.
    private var engine: AVAudioEngine?
    private var independentCapture: IndependentAudioInputCapture?
    private var audioFileWriter: SynchronizedAudioFileWriter?
    // The continuation and queue counters are shared with capture callbacks on
    // audio threads, so every access goes through `streamingBufferLock`.
    nonisolated(unsafe) private var bufferContinuation: AsyncStream<CapturedAudioChunk>.Continuation?
    nonisolated private let streamingBufferLock = NSLock()
    nonisolated(unsafe) private var streamingPublishedChunkCount = 0
    nonisolated(unsafe) private var streamingDroppedChunkCount = 0

    private(set) var outputURL: URL?

    /// The audio format used by the engine's input node (available after streaming start)
    private(set) var inputFormat: AVAudioFormat?

    deinit {
        stopAll()
    }

    /// Request microphone permission if needed.
    func requestPermission() async throws {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status == .authorized { return }
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        if !granted { throw RecorderError.permissionDenied }
    }

    // MARK: - Streaming Mode (AVAudioEngine)

    /// Start recording with AVAudioEngine, returning a stream of buffers for real-time transcription.
    func startStreaming() throws -> AsyncStream<CapturedAudioChunk> {
        stopAll()

        if let device = try AudioInputDeviceManager.shared.selectedExplicitDevice() {
            return try startIndependentStreaming(device: device)
        }

        let engine = AVAudioEngine()
        try AudioInputDeviceManager.shared.applySelection(to: engine)
        let inputNode = engine.inputNode
        let hardwareFormat = inputNode.outputFormat(forBus: 0)

        logInfo("AudioRecorder: Hardware format: \(hardwareFormat)")

        // Create backup WAV file
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("eva-\(UUID().uuidString).wav")

        let audioFile = try AVAudioFile(
            forWriting: url,
            settings: hardwareFormat.settings,
            commonFormat: hardwareFormat.commonFormat,
            interleaved: hardwareFormat.isInterleaved
        )
        let audioFileWriter = SynchronizedAudioFileWriter(file: audioFile)

        self.engine = engine
        self.audioFileWriter = audioFileWriter
        self.outputURL = url
        self.inputFormat = hardwareFormat

        // Retain a bounded opening segment while the cloud transport connects.
        // The queue must outlast ordinary Gemini Live setup so the first spoken
        // words reach the backend rather than being replaced by newer buffers.
        resetStreamingBufferDiagnostics()
        let stream = AsyncStream<CapturedAudioChunk>(
            bufferingPolicy: .bufferingNewest(StreamingCaptureBufferPolicy.maximumPendingChunks)
        ) { continuation in
            self.setBufferContinuation(continuation)

            // A 4096-frame buffer keeps latency below a tenth of a second on
            // typical hardware while substantially reducing callback, conversion,
            // WebSocket, and logging pressure.
            inputNode.installTap(onBus: 0, bufferSize: 4096, format: hardwareFormat) { [weak self, audioFileWriter] buffer, _ in
                // Write to backup file
                audioFileWriter.write(buffer)

                // Compute audio level from RMS
                self?.updateAudioLevel(from: buffer)

                // The tap's buffer is borrowed from AVAudioEngine and may be reused as soon as this
                // callback returns. Publish an owned snapshot, and keep Speech.framework entirely
                // out of the cloud-transcription path.
                guard let chunk = CapturedAudioChunk(copying: buffer) else {
                    logError("AudioRecorder: Could not copy an input buffer; dropping the chunk")
                    return
                }
                self?.publishStreamingChunk(chunk, continuation: continuation)
            }
        }

        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            engine.stop()
            self.engine = nil
            finishBufferContinuation()
            sealAudioFileWriter()
            discardOutputFile()
            inputFormat = nil
            throw RecorderError.engineStartFailed(error.localizedDescription)
        }
        isRecording = true
        logInfo("AudioRecorder: Streaming started")

        return stream
    }

    private func startIndependentStreaming(device: AudioInputDevice) throws -> AsyncStream<CapturedAudioChunk> {
        let capture = try IndependentAudioInputCapture(
            deviceUID: device.id,
            deviceName: device.name,
            sampleRate: 48_000
        )
        let hardwareFormat = capture.format
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("eva-\(UUID().uuidString).wav")
        let audioFile = try AVAudioFile(
            forWriting: url,
            settings: hardwareFormat.settings,
            commonFormat: hardwareFormat.commonFormat,
            interleaved: hardwareFormat.isInterleaved
        )
        let audioFileWriter = SynchronizedAudioFileWriter(file: audioFile)

        self.independentCapture = capture
        self.audioFileWriter = audioFileWriter
        self.outputURL = url
        self.inputFormat = hardwareFormat

        resetStreamingBufferDiagnostics()
        let stream = AsyncStream<CapturedAudioChunk>(
            bufferingPolicy: .bufferingNewest(StreamingCaptureBufferPolicy.maximumPendingChunks)
        ) { continuation in
            self.setBufferContinuation(continuation)
        }
        do {
            try capture.start { [weak self, audioFileWriter] buffer in
                audioFileWriter.write(buffer)
                self?.updateAudioLevel(from: buffer)
                guard let chunk = CapturedAudioChunk(copying: buffer) else {
                    logError("AudioRecorder: Could not copy an independent input buffer; dropping the chunk")
                    return
                }
                self?.publishStreamingChunk(chunk)
            }
        } catch {
            independentCapture = nil
            finishBufferContinuation()
            sealAudioFileWriter()
            discardOutputFile()
            inputFormat = nil
            throw error
        }
        isRecording = true
        logInfo("AudioRecorder: Streaming started with output-independent input")
        return stream
    }

    /// Stop streaming and close the buffer stream. Returns the backup file URL.
    func stopStreaming() -> URL? {
        if engine != nil {
            engine?.inputNode.removeTap(onBus: 0)
        }
        engine?.stop()
        engine = nil
        independentCapture?.stop()
        independentCapture = nil

        finishBufferContinuation()
        sealAudioFileWriter()
        inputFormat = nil

        isRecording = false
        audioLevel = 0.0
        logInfo("AudioRecorder: Streaming stopped")
        return outputURL
    }

    /// Snapshot capture-to-transcriber queue health without exposing its
    /// continuation or allowing callers to mutate recorder state.
    func streamingBufferDiagnostics() -> StreamingCaptureBufferDiagnostics {
        streamingBufferLock.lock()
        defer { streamingBufferLock.unlock() }
        return StreamingCaptureBufferDiagnostics(
            publishedChunks: streamingPublishedChunkCount,
            droppedChunks: streamingDroppedChunkCount
        )
    }

    private func setBufferContinuation(
        _ continuation: AsyncStream<CapturedAudioChunk>.Continuation
    ) {
        streamingBufferLock.lock()
        bufferContinuation = continuation
        streamingBufferLock.unlock()
    }

    /// Detach under the lock so a callback in flight either publishes before
    /// the stream ends or sees no continuation; finish outside the lock.
    private func finishBufferContinuation() {
        streamingBufferLock.lock()
        let continuation = bufferContinuation
        bufferContinuation = nil
        streamingBufferLock.unlock()
        continuation?.finish()
    }

    private func resetStreamingBufferDiagnostics() {
        streamingBufferLock.lock()
        streamingPublishedChunkCount = 0
        streamingDroppedChunkCount = 0
        streamingBufferLock.unlock()
    }

    nonisolated private func publishStreamingChunk(
        _ chunk: CapturedAudioChunk,
        continuation: AsyncStream<CapturedAudioChunk>.Continuation? = nil
    ) {
        streamingBufferLock.lock()
        defer { streamingBufferLock.unlock() }

        let activeContinuation = continuation ?? bufferContinuation
        guard let activeContinuation else { return }

        streamingPublishedChunkCount += 1
        if case .dropped = activeContinuation.yield(chunk) {
            streamingDroppedChunkCount += 1
        }
    }

    nonisolated private func updateAudioLevel(from buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return }

        var sum: Float = 0
        for i in 0..<frameLength {
            sum += channelData[i] * channelData[i]
        }
        let rms = sqrt(sum / Float(frameLength))
        let db = 20 * log10(max(rms, 1e-6))
        let normalized = max(0, min(1, (db + 50) / 50))

        DispatchQueue.main.async { [weak self] in
            self?.audioLevel = normalized
        }
    }

    // MARK: - File-based Mode

    /// Begin recording to a temp file while honoring Eva's selected input.
    func start() throws {
        stopAll()

        if let device = try AudioInputDeviceManager.shared.selectedExplicitDevice() {
            try startIndependentFileRecording(device: device)
            return
        }

        let engine = AVAudioEngine()
        try AudioInputDeviceManager.shared.applySelection(to: engine)
        let inputNode = engine.inputNode
        let hardwareFormat = inputNode.outputFormat(forBus: 0)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("eva-\(UUID().uuidString).wav")

        let audioFile = try AVAudioFile(
            forWriting: url,
            settings: hardwareFormat.settings,
            commonFormat: hardwareFormat.commonFormat,
            interleaved: hardwareFormat.isInterleaved
        )
        let audioFileWriter = SynchronizedAudioFileWriter(file: audioFile)

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: hardwareFormat) { [weak self, audioFileWriter] buffer, _ in
            audioFileWriter.write(buffer)
            self?.updateAudioLevel(from: buffer)
        }

        self.engine = engine
        self.audioFileWriter = audioFileWriter
        outputURL = url
        inputFormat = hardwareFormat

        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            self.engine = nil
            sealAudioFileWriter()
            discardOutputFile()
            inputFormat = nil
            throw RecorderError.engineStartFailed(error.localizedDescription)
        }

        isRecording = true
        logInfo("AudioRecorder: File recording started")
    }

    private func startIndependentFileRecording(device: AudioInputDevice) throws {
        let capture = try IndependentAudioInputCapture(
            deviceUID: device.id,
            deviceName: device.name,
            sampleRate: 48_000
        )
        let hardwareFormat = capture.format
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("eva-\(UUID().uuidString).wav")
        let audioFile = try AVAudioFile(
            forWriting: url,
            settings: hardwareFormat.settings,
            commonFormat: hardwareFormat.commonFormat,
            interleaved: hardwareFormat.isInterleaved
        )
        let audioFileWriter = SynchronizedAudioFileWriter(file: audioFile)

        self.independentCapture = capture
        self.audioFileWriter = audioFileWriter
        outputURL = url
        inputFormat = hardwareFormat

        do {
            try capture.start { [weak self, audioFileWriter] buffer in
                audioFileWriter.write(buffer)
                self?.updateAudioLevel(from: buffer)
            }
        } catch {
            independentCapture = nil
            sealAudioFileWriter()
            discardOutputFile()
            inputFormat = nil
            throw error
        }
        isRecording = true
        logInfo("AudioRecorder: File recording started with output-independent input")
    }

    /// Stop file recording and return the captured file URL.
    func stop() -> URL? {
        if engine != nil {
            engine?.inputNode.removeTap(onBus: 0)
        }
        engine?.stop()
        engine = nil
        independentCapture?.stop()
        independentCapture = nil
        sealAudioFileWriter()
        inputFormat = nil
        isRecording = false
        audioLevel = 0.0
        logInfo("AudioRecorder: File recording stopped")
        return outputURL
    }

    /// Idempotent cleanup used by all error, cancellation, and termination paths.
    @discardableResult
    func stopAll() -> URL? {
        let url = outputURL

        if engine != nil {
            engine?.inputNode.removeTap(onBus: 0)
        }
        engine?.stop()
        engine = nil
        independentCapture?.stop()
        independentCapture = nil
        finishBufferContinuation()
        sealAudioFileWriter()
        inputFormat = nil

        isRecording = false
        audioLevel = 0.0
        return url
    }

    /// A start that failed after creating its WAV header owns that file; nobody
    /// else will learn its URL, so remove it here.
    private func discardOutputFile() {
        guard let url = outputURL else { return }
        outputURL = nil
        try? FileManager.default.removeItem(at: url)
    }

    /// Close the underlying AVAudioFile synchronously even when an engine tap
    /// still retains its wrapper. This removes deallocation timing from the
    /// sealed-file contract and surfaces any callback write failure once.
    private func sealAudioFileWriter() {
        guard let audioFileWriter else { return }
        let report = audioFileWriter.seal()
        self.audioFileWriter = nil
        if let writeFailureDescription = report.writeFailureDescription {
            logError("AudioRecorder: Backup audio write failed: \(writeFailureDescription)")
        }
    }

}
