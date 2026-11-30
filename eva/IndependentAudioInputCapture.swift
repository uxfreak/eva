//
//  IndependentAudioInputCapture.swift
//  eva
//
//  PURPOSE: Capture one explicitly selected microphone independently of the
//           system output device and its sample-rate clock.
//  DOES NOT OWN: Recorder state, files, transcription, or system defaults.
//  INPUTS: A Core Audio device UID and an ordered PCM-buffer callback.
//  OUTPUTS: Device-native PCM buffers delivered on a private serial queue.
//  INVARIANTS: Never changes the system input/output devices; stop() is
//              idempotent; callback buffers are owned for the callback lifetime.
//  EFFECTS: Starts and stops one AVCaptureSession.
//

@preconcurrency import AVFoundation
import CoreMedia
import Foundation

enum IndependentAudioInputCaptureError: LocalizedError {
    case deviceUnavailable(String)
    case cannotCreateInput(String)
    case cannotConfigureSession
    case invalidFormat
    case startFailed

    var errorDescription: String? {
        switch self {
        case .deviceUnavailable(let name):
            return "The selected microphone \"\(name)\" is unavailable to audio capture."
        case .cannotCreateInput(let message):
            return "Could not open the selected microphone: \(message)"
        case .cannotConfigureSession:
            return "Could not configure independent microphone capture."
        case .invalidFormat:
            return "The selected microphone did not provide a valid PCM format."
        case .startFailed:
            return "The selected microphone capture session did not start."
        }
    }
}

final class IndependentAudioInputCapture: NSObject, @unchecked Sendable {
    typealias BufferHandler = @Sendable (AVAudioPCMBuffer) -> Void

    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private let callbackQueue = DispatchQueue(label: "ai.kolam.eva.independent-audio-input")
    private let lock = NSLock()
    nonisolated(unsafe) private var handler: BufferHandler?
    nonisolated(unsafe) private var loggedFirstFormat = false
    /// One resampler per capture, touched only on `callbackQueue`. Reusing it
    /// keeps filter history and buffered tail frames across callbacks; a fresh
    /// converter per buffer clicks and drops samples at every boundary.
    nonisolated(unsafe) private var converter: AVAudioConverter?

    let format: AVAudioFormat
    let deviceName: String

    init(deviceUID: String, deviceName: String, sampleRate: Double) throws {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external],
            mediaType: .audio,
            position: .unspecified
        )
        guard let device = discovery.devices.first(where: { $0.uniqueID == deviceUID }) else {
            throw IndependentAudioInputCaptureError.deviceUnavailable(deviceName)
        }

        let input: AVCaptureDeviceInput
        do {
            input = try AVCaptureDeviceInput(device: device)
        } catch {
            throw IndependentAudioInputCaptureError.cannotCreateInput(error.localizedDescription)
        }

        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: 1,
            interleaved: false
        ) else {
            throw IndependentAudioInputCaptureError.invalidFormat
        }
        self.format = format
        self.deviceName = deviceName

        super.init()

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw IndependentAudioInputCaptureError.cannotConfigureSession
        }
        session.addInput(input)
        session.addOutput(output)
        output.audioSettings = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: true,
        ]
        output.setSampleBufferDelegate(self, queue: callbackQueue)
    }

    func start(handler: @escaping BufferHandler) throws {
        lock.lock()
        self.handler = handler
        lock.unlock()

        session.startRunning()
        guard session.isRunning else {
            stop()
            throw IndependentAudioInputCaptureError.startFailed
        }
        logInfo("AudioRecorder: Independent input started for \(deviceName) at \(Int(format.sampleRate)) Hz")
    }

    func stop() {
        output.setSampleBufferDelegate(nil, queue: nil)
        if session.isRunning {
            session.stopRunning()
        }
        lock.lock()
        handler = nil
        lock.unlock()
    }
}

extension IndependentAudioInputCapture: AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0,
              let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(description),
              let sourceFormat = AVAudioFormat(streamDescription: streamDescription),
              let sourceBuffer = AVAudioPCMBuffer(
                pcmFormat: sourceFormat,
                frameCapacity: AVAudioFrameCount(frameCount)
              ) else { return }

        sourceBuffer.frameLength = AVAudioFrameCount(frameCount)
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sampleBuffer,
            at: 0,
            frameCount: Int32(frameCount),
            into: sourceBuffer.mutableAudioBufferList
        ) == noErr else { return }

        let deliveredBuffer: AVAudioPCMBuffer
        if sourceFormat == format {
            deliveredBuffer = sourceBuffer
        } else {
            if converter?.inputFormat != sourceFormat {
                converter = AVAudioConverter(from: sourceFormat, to: format)
            }
            guard let converter else { return }
            let ratio = format.sampleRate / sourceFormat.sampleRate
            // Headroom for frames the converter held back on the previous call.
            guard let converted = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(max(1, ceil(Double(frameCount) * ratio) + 64))
            ) else { return }
            var conversionError: NSError?
            var suppliedInput = false
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                guard !suppliedInput else {
                    inputStatus.pointee = .noDataNow
                    return nil
                }
                suppliedInput = true
                inputStatus.pointee = .haveData
                return sourceBuffer
            }
            guard conversionError == nil, status != .error, converted.frameLength > 0 else { return }
            deliveredBuffer = converted
        }

        if !loggedFirstFormat {
            loggedFirstFormat = true
            let sourceFormatDescription = sourceFormat.description
            Task { @MainActor in
                logInfo("AudioRecorder: Independent source format: \(sourceFormatDescription)")
            }
        }
        lock.lock()
        let handler = self.handler
        lock.unlock()
        handler?(deliveredBuffer)
    }
}
