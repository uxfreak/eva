import AudioToolbox
import AVFoundation
import Combine
import CoreAudio
import Foundation

struct AudioInputDevice: Identifiable, Equatable, Hashable {
    let id: String
    let deviceID: AudioDeviceID
    let name: String
}

enum AudioInputSelectionError: LocalizedError {
    case deviceUnavailable(String)
    case deviceSelectionFailed(String)

    var errorDescription: String? {
        switch self {
        case .deviceUnavailable(let name):
            return "The selected microphone \"\(name)\" is no longer available."
        case .deviceSelectionFailed(let message):
            return "Could not select the microphone: \(message)"
        }
    }
}

/// CoreAudio device catalog and persisted Eva-local input selection.
/// Selecting a device here does not change the Mac's system default input.
final class AudioInputDeviceManager: ObservableObject {
    static let shared = AudioInputDeviceManager()
    static let systemDefaultID = "__eva_system_default_input__"
    static let selectedDeviceKey = "selectedAudioInputDeviceUID"

    @Published private(set) var devices: [AudioInputDevice] = []
    @Published private(set) var defaultDeviceID: AudioDeviceID?
    @Published var selectedDeviceUID: String {
        didSet {
            UserDefaults.standard.set(selectedDeviceUID, forKey: Self.selectedDeviceKey)
        }
    }

    private init() {
        selectedDeviceUID = UserDefaults.standard.string(forKey: Self.selectedDeviceKey)
            ?? Self.systemDefaultID
        refresh()
    }

    var selectedDeviceName: String {
        if selectedDeviceUID == Self.systemDefaultID {
            return "System Default"
        }
        return devices.first(where: { $0.id == selectedDeviceUID })?.name ?? "Unavailable"
    }

    /// Resolve the user's explicit selection without mutating any system-wide
    /// default. Explicit devices can be captured independently of the Mac's
    /// output clock (important when AirPlay output is fixed at 44.1 kHz).
    func selectedExplicitDevice() throws -> AudioInputDevice? {
        refresh()
        guard selectedDeviceUID != Self.systemDefaultID else { return nil }
        guard let device = devices.first(where: { $0.id == selectedDeviceUID }) else {
            throw AudioInputSelectionError.deviceUnavailable(selectedDeviceName)
        }
        guard Self.halResponds(deviceID: device.deviceID, timeout: 2.0) else {
            throw AudioInputSelectionError.deviceSelectionFailed(
                "audio system unresponsive for \(device.name) (HAL timeout — restarting coreaudiod may be required)"
            )
        }
        return device
    }

    func refresh() {
        defaultDeviceID = Self.readDefaultInputDeviceID()
        devices = Self.readInputDevices().sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Apply Eva's selection to this engine only. The engine must not be running.
    func applySelection(to engine: AVAudioEngine) throws {
        refresh()
        guard selectedDeviceUID != Self.systemDefaultID else {
            logInfo("AudioInput: Using system default input")
            return
        }

        guard let device = devices.first(where: { $0.id == selectedDeviceUID }) else {
            throw AudioInputSelectionError.deviceUnavailable(selectedDeviceName)
        }

        // Touching engine.inputNode instantiates the IO unit and queries the
        // device's hardware format synchronously over HAL IPC. If coreaudiod
        // (or the device's driver) is wedged, that call never returns and the
        // recording pipeline hangs forever (seen 27 Aug 2026: SiriRemoteMic
        // GetSubDevices froze both eva and coreaudiod). Probe the same HAL
        // path with a timeout first so a wedged audio stack fails selection
        // through the existing error path instead of hanging the app.
        guard Self.halResponds(deviceID: device.deviceID, timeout: 2.0) else {
            throw AudioInputSelectionError.deviceSelectionFailed(
                "audio system unresponsive for \(device.name) (HAL timeout — restarting coreaudiod may be required)")
        }

        do {
            try engine.inputNode.auAudioUnit.setDeviceID(device.deviceID)
            logInfo("AudioInput: Selected \(device.name) (\(device.deviceID))")
        } catch {
            throw AudioInputSelectionError.deviceSelectionFailed(error.localizedDescription)
        }
    }

    /// Ask the HAL for the device's nominal sample rate on a detached thread
    /// and give up after `timeout`. A healthy stack answers in microseconds;
    /// a wedged one blocks forever — the detached thread is deliberately
    /// abandoned in that case so the caller stays responsive.
    private static func halResponds(deviceID: AudioDeviceID, timeout: TimeInterval) -> Bool {
        let done = DispatchSemaphore(value: 0)
        let answered = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
        answered.initialize(to: false)
        Thread.detachNewThread {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyNominalSampleRate,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var rate: Float64 = 0
            var size = UInt32(MemoryLayout<Float64>.size)
            answered.pointee = AudioObjectGetPropertyData(
                deviceID, &address, 0, nil, &size, &rate
            ) == noErr
            done.signal()
        }
        guard done.wait(timeout: .now() + timeout) == .success else { return false }
        let ok = answered.pointee
        answered.deallocate()
        return ok
    }

    private static func readInputDevices() -> [AudioInputDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size
        ) == noErr else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceIDs
        ) == noErr else { return [] }

        return deviceIDs.compactMap { deviceID in
            guard inputChannelCount(for: deviceID) > 0,
                  let uid = stringProperty(
                    deviceID,
                    selector: kAudioDevicePropertyDeviceUID,
                    scope: kAudioObjectPropertyScopeGlobal
                  ),
                  let name = stringProperty(
                    deviceID,
                    selector: kAudioObjectPropertyName,
                    scope: kAudioObjectPropertyScopeGlobal
                  ),
                  !name.hasPrefix("CADefaultDeviceAggregate-") else { return nil }
            return AudioInputDevice(id: uid, deviceID: deviceID, name: name)
        }
    }

    private static func readDefaultInputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else { return nil }
        return deviceID
    }

    private static func inputChannelCount(for deviceID: AudioDeviceID) -> Int {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr,
              size > 0 else { return 0 }

        let storage = UnsafeMutableRawPointer.allocate(
            byteCount: Int(size),
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { storage.deallocate() }

        let list = storage.bindMemory(to: AudioBufferList.self, capacity: 1)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, list) == noErr else {
            return 0
        }
        return UnsafeMutableAudioBufferListPointer(list).reduce(0) {
            $0 + Int($1.mNumberChannels)
        }
    }

    private static func stringProperty(
        _ objectID: AudioObjectID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope
    ) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(
            objectID, &address, 0, nil, &size, &value
        ) == noErr, let value else { return nil }
        return value.takeUnretainedValue() as String
    }
}
