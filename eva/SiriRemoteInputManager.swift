import AppKit
import Combine
import Foundation
import IOKit.hid

private let siriRemoteMatchedCallback: IOHIDDeviceCallback = { context, result, _, device in
    guard result == kIOReturnSuccess, let context else { return }
    let manager = Unmanaged<SiriRemoteInputManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleDeviceMatched(device)
}

private let siriRemoteRemovedCallback: IOHIDDeviceCallback = { context, _, _, device in
    guard let context else { return }
    let manager = Unmanaged<SiriRemoteInputManager>.fromOpaque(context).takeUnretainedValue()
    manager.handleDeviceRemoved(device)
}

private let siriRemoteReportCallback: IOHIDReportCallback = {
    context, result, _, _, reportID, report, reportLength in
    guard result == kIOReturnSuccess, let context else { return }
    let manager = Unmanaged<SiriRemoteInputManager>.fromOpaque(context).takeUnretainedValue()
    let bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
    manager.handleInputReport(reportID: Int(reportID), bytes: bytes)
}

/// Read-only HID adapter for the paired third-generation Siri Remote (A2854).
/// It never seizes the device and never sends output or feature reports, so it
/// can coexist with the normal macOS driver and pointing-device software.
final class SiriRemoteInputManager: ObservableObject {
    static let shared = SiriRemoteInputManager()

    static let enabledKey = "useSiriRemotePushToTalk"

    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled {
                start()
            } else {
                stop()
            }
        }
    }

    @Published private(set) var isConnected = false
    @Published private(set) var statusText = "Not connected"

    private var hidManager: IOHIDManager?
    private var microphoneDecoder = SiriRemoteMicrophoneDecoder()
    private var buttonEventFilter = SiriRemoteButtonEventFilter()
    private var matchedDeviceCount = 0

    private init() {
        isEnabled = UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    func start() {
        guard isEnabled, hidManager == nil else { return }

        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: 0x004C,
            kIOHIDProductIDKey: 0x0315,
            kIOHIDPrimaryUsagePageKey: 0x000C,
            kIOHIDPrimaryUsageKey: 0x0001
        ]

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)
        IOHIDManagerRegisterDeviceMatchingCallback(manager, siriRemoteMatchedCallback, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, siriRemoteRemovedCallback, context)
        IOHIDManagerRegisterInputReportCallback(manager, siriRemoteReportCallback, context)
        IOHIDManagerScheduleWithRunLoop(
            manager,
            CFRunLoopGetMain(),
            CFRunLoopMode.commonModes.rawValue
        )

        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(
                manager,
                CFRunLoopGetMain(),
                CFRunLoopMode.commonModes.rawValue
            )
            statusText = result == kIOReturnNotPermitted
                ? "Allow Input Monitoring"
                : String(format: "Unavailable (0x%08x)", result)
            logError("SiriRemote: IOHIDManagerOpen failed 0x\(String(format: "%08x", result))")
            return
        }

        hidManager = manager
        statusText = "Waiting for remote"
        logInfo("SiriRemote: Read-only push-to-talk monitor started")
    }

    func stop() {
        let wasMicrophonePressed = microphoneDecoder.isPressed
        microphoneDecoder = SiriRemoteMicrophoneDecoder()
        buttonEventFilter = SiriRemoteButtonEventFilter()
        if wasMicrophonePressed {
            post(.evaStopRecordingHotkey)
        }

        guard let manager = hidManager else {
            isConnected = false
            statusText = isEnabled ? "Not connected" : "Off"
            return
        }

        IOHIDManagerUnscheduleFromRunLoop(
            manager,
            CFRunLoopGetMain(),
            CFRunLoopMode.commonModes.rawValue
        )
        IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        hidManager = nil
        matchedDeviceCount = 0
        isConnected = false
        statusText = isEnabled ? "Not connected" : "Off"
        logInfo("SiriRemote: Push-to-talk monitor stopped")
    }

    func openInputMonitoringSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    fileprivate func handleDeviceMatched(_ device: IOHIDDevice) {
        matchedDeviceCount += 1
        isConnected = true
        statusText = "Connected — hold Siri"
        let serial = IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String
        logInfo("SiriRemote: Connected \(serial ?? "A2854")")
    }

    fileprivate func handleDeviceRemoved(_ device: IOHIDDevice) {
        matchedDeviceCount = max(0, matchedDeviceCount - 1)
        if matchedDeviceCount == 0 {
            let wasMicrophonePressed = microphoneDecoder.isPressed
            microphoneDecoder = SiriRemoteMicrophoneDecoder()
            buttonEventFilter = SiriRemoteButtonEventFilter()
            if wasMicrophonePressed {
                post(.evaStopRecordingHotkey)
            }
            isConnected = false
            statusText = "Waiting for remote"
            logInfo("SiriRemote: Disconnected")
        }
    }

    fileprivate func handleInputReport(reportID: Int, bytes: [UInt8]) {
        guard isEnabled else { return }
        let decodedEvents = microphoneDecoder.ingest(reportID: reportID, bytes: bytes)
        let events = buttonEventFilter.ingest(
            decodedEvents,
            timestamp: ProcessInfo.processInfo.systemUptime
        )

        if !decodedEvents.isEmpty, events.isEmpty {
            logDebug("SiriRemote: Suppressed post-release microphone bounce")
        }

        for event in events {
            switch event {
            case .microphonePressed:
                logInfo("SiriRemote: Siri pressed — start recording")
                post(.evaStartRecordingHotkey)
            case .microphoneReleased:
                logInfo("SiriRemote: Siri released — stop recording")
                post(.evaStopRecordingHotkey)
            case .backPressed:
                logInfo("SiriRemote: Back pressed — request cancellation")
                post(.evaCancelRecording)
            }
        }
    }

    private func post(_ name: Notification.Name) {
        if Thread.isMainThread {
            NotificationCenter.default.post(name: name, object: self)
        } else {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: name, object: self)
            }
        }
    }
}
