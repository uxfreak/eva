//
//  SystemAudioDucker.swift
//  eva
//
//  PURPOSE: While fn is held, fade the Mac's speaker volume down so call audio and videos don't
//           leak back into the microphone; fade it back when the dictation ends.
//  INVARIANTS: Acts only on speakers (built-in or wired/USB speakers), never on headphones or
//              Bluetooth, where nothing leaks. Restores only if the user hasn't changed the volume
//              meanwhile. Always restores on quit. Setting: `duckSystemAudio` (default on).
//

import AudioToolbox
import CoreAudio
import Foundation

@MainActor
final class SystemAudioDucker {
    static let shared = SystemAudioDucker()
    static let settingKey = "duckSystemAudio"
    /// Share of the current volume kept while dictating.
    private let duckedShare: Float32 = 0.12

    private var saved: (device: AudioDeviceID, volume: Float32, ducked: Float32)?
    /// True once the fade down has landed; before that, any volume seen is Eva's own fade.
    private var landed = false
    private var fadeTask: Task<Void, Never>?

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.settingKey) as? Bool ?? true
    }

    func duck() {
        guard isEnabled, saved == nil else { return }
        let device = Self.defaultOutputDevice()
        guard device != 0, Self.isSpeaker(device), let volume = Self.volume(of: device), volume > 0.02 else { return }
        let target = volume * duckedShare
        saved = (device, volume, target)
        landed = false
        fade(device, from: volume, to: target, ms: 140) { [weak self] in
            // Devices round volume to their own steps: remember where it actually landed.
            guard let self, let value = Self.volume(of: device), self.saved?.device == device else { return }
            self.saved?.ducked = value
            self.landed = true
        }
        logInfo("SystemAudioDucker: speakers lowered while dictating")
    }

    func restore() {
        guard let saved else { return }
        self.saved = nil
        let fadeWasRunning = !landed
        fadeTask?.cancel()
        guard let current = Self.volume(of: saved.device) else { return }
        // The user moved the volume while holding fn: leave their choice alone. A volume seen
        // while Eva's own fade was still running is Eva's, so it always restores then.
        guard fadeWasRunning || abs(current - saved.ducked) < 0.06 else {
            logInfo("SystemAudioDucker: volume changed while dictating; not restoring")
            return
        }
        fade(saved.device, from: current, to: saved.volume, ms: 320)
    }

    /// Immediate restore for quit.
    func restoreNow() {
        fadeTask?.cancel()
        guard let saved else { return }
        self.saved = nil
        Self.setVolume(saved.volume, of: saved.device)
    }

    private func fade(_ device: AudioDeviceID, from: Float32, to: Float32, ms: Int, done: (() -> Void)? = nil) {
        fadeTask?.cancel()
        fadeTask = Task { @MainActor in
            let steps = 8
            for step in 1...steps {
                guard !Task.isCancelled else { return }
                let t = Float32(step) / Float32(steps)
                Self.setVolume(from + (to - from) * t, of: device)
                try? await Task.sleep(for: .milliseconds(ms / steps))
            }
            Self.setVolume(to, of: device)
            done?()
        }
    }

    // MARK: - Core Audio

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultOutputDevice() -> AudioDeviceID {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device)
        return device
    }

    /// Speakers leak into the mic; headphones and Bluetooth (AirPods, headsets) don't.
    private static func isSpeaker(_ device: AudioDeviceID) -> Bool {
        var transport = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var addr = address(kAudioDevicePropertyTransportType)
        AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &transport)
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE { return false }
        var source = UInt32(0)
        var sourceAddr = address(kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput)
        size = UInt32(MemoryLayout<UInt32>.size)
        if AudioObjectGetPropertyData(device, &sourceAddr, 0, nil, &size, &source) == noErr {
            return source != 0x6864_706E  // 'hdpn': headphones in the jack
        }
        return true
    }

    private static func volume(of device: AudioDeviceID) -> Float32? {
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectHasProperty(device, &addr),
              AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &volume) == noErr else { return nil }
        return volume
    }

    private static func setVolume(_ volume: Float32, of device: AudioDeviceID) {
        var value = max(0, min(1, volume))
        var addr = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
    }
}
