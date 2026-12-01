//
//  SystemAudioDucker.swift
//  eva
//
//  PURPOSE: While fn is held, fade the Mac's speaker volume down so call audio and videos don't
//           leak back into the microphone; fade it back when the dictation ends.
//  INVARIANTS: Acts only on speakers (built-in or wired/USB speakers), never on headphones or
//              Bluetooth, where nothing leaks. Only ducks when another app is actually playing
//              sound (Core Audio's per-process "running output", Eva's own sounds left out), so a
//              quiet Mac's volume is never touched. Restores only if the user hasn't changed the
//              volume meanwhile. Always restores on quit. Setting: `duckSystemAudio` (default on).
//  THREADING: Every Core Audio call runs on one serial queue. On some devices a single volume
//             write blocks ~86 ms (measured on a USB output, 1 Dec 2026); on the main thread that
//             froze the notch readout at every press and release. All state lives on the queue.
//

import AudioToolbox
import CoreAudio
import Foundation

final class SystemAudioDucker: @unchecked Sendable {
    static let shared = SystemAudioDucker()
    static let settingKey = "duckSystemAudio"

    /// Share of the current volume kept while dictating.
    private let duckedShare: Float32 = 0.12
    private let queue = DispatchQueue(label: "ai.kolam.eva.speaker-fade", qos: .userInitiated)

    // Queue-confined state.
    private var saved: (device: AudioDeviceID, volume: Float32, ducked: Float32)?
    private var landed = false
    /// Bumped by every duck/restore so an older fade stops at its next step.
    private var generation = 0

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.settingKey) as? Bool ?? true
    }

    /// Returns at once; the work happens on the audio queue.
    func duck() {
        guard isEnabled else { return }
        queue.async { self.duckOnQueue() }
    }

    /// Returns at once; the work happens on the audio queue.
    func restore() {
        queue.async { self.restoreOnQueue() }
    }

    /// Blocking restore for quit, so the volume is back before the process ends.
    func restoreNow() {
        queue.sync {
            generation += 1
            guard let saved else { return }
            self.saved = nil
            Self.setVolume(saved.volume, of: saved.device)
        }
    }

    // MARK: - Queue

    private func duckOnQueue() {
        guard saved == nil else { return }
        let device = Self.defaultOutputDevice()
        guard device != 0, Self.isSpeaker(device), let volume = Self.volume(of: device), volume > 0.02 else { return }
        guard Self.otherAppIsPlaying() else {
            logInfo("SystemAudioDucker: nothing else playing; volume left alone")
            return
        }
        let target = volume * duckedShare
        saved = (device, volume, target)
        landed = false
        generation += 1
        let mine = generation
        fade(device, from: volume, to: target, generation: mine)
        guard generation == mine else { return }
        // Devices round volume to their own steps: remember where it actually landed.
        if let value = Self.volume(of: device) { saved?.ducked = value }
        landed = true
        logInfo("SystemAudioDucker: speakers lowered while dictating")
    }

    private func restoreOnQueue() {
        guard let saved else { return }
        self.saved = nil
        let fadeWasRunning = !landed
        generation += 1
        let mine = generation
        guard let current = Self.volume(of: saved.device) else { return }
        // The user moved the volume while holding fn: leave their choice alone. A volume seen
        // while Eva's own fade was still running is Eva's, so it always restores then.
        guard fadeWasRunning || abs(current - saved.ducked) < 0.06 else {
            logInfo("SystemAudioDucker: volume changed while dictating; not restoring")
            return
        }
        fade(saved.device, from: current, to: saved.volume, generation: mine)
    }

    /// Three writes; each takes long enough on slow devices that three read as a fade.
    private func fade(_ device: AudioDeviceID, from: Float32, to: Float32, generation mine: Int) {
        for step in 1...3 {
            guard generation == mine else { return }
            Self.setVolume(from + (to - from) * Float32(step) / 3, of: device)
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

    /// True when any process other than Eva is sending audio out right now (macOS 14+). A call app
    /// counts for the whole call, even in quiet moments; that is the case worth ducking for.
    private static func otherAppIsPlaying() -> Bool {
        var addr = address(kAudioHardwarePropertyProcessObjectList)
        var size = UInt32(0)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return true }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &processes) == noErr else { return true }
        let me = getpid()
        for process in processes {
            var running = UInt32(0)
            var valueSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddr = address(kAudioProcessPropertyIsRunningOutput)
            guard AudioObjectGetPropertyData(process, &runningAddr, 0, nil, &valueSize, &running) == noErr, running != 0 else { continue }
            var pid = pid_t(0)
            valueSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddr = address(kAudioProcessPropertyPID)
            AudioObjectGetPropertyData(process, &pidAddr, 0, nil, &valueSize, &pid)
            if pid != me { return true }
        }
        return false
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
