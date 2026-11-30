import AppKit
import Combine
import KeyboardShortcuts
import Carbon.HIToolbox

// MARK: - Notification Names

extension Notification.Name {
    static let evaToggleRecordingHotkey = Notification.Name("evaToggleRecordingHotkey")
    static let evaStartRecordingHotkey = Notification.Name("evaStartRecordingHotkey")
    static let evaStopRecordingHotkey = Notification.Name("evaStopRecordingHotkey")
    static let evaCancelRecording = Notification.Name("evaCancelRecording")
    static let evaClosePopover = Notification.Name("evaClosePopover")
}

// MARK: - Keyboard Shortcut Names

extension KeyboardShortcuts.Name {
    // Default custom shortcut (Option + Space)
    static let toggleRecording = Self("toggleRecording", default: .init(.space, modifiers: [.option]))
    // Paste the newest transcript anywhere (not Cmd+Shift+V: apps use it for "paste and match style").
    static let pasteLast = Self("pasteLast", default: .init(.v, modifiers: [.control, .option]))
}

// MARK: - HotKey Manager

final class HotKeyManager: ObservableObject {
    static let shared = HotKeyManager()

    /// Push-to-talk mode: Hold Fn to record, release to stop
    /// When disabled: Use custom keyboard shortcut to toggle
    @Published var usePushToTalk: Bool {
        didSet {
            UserDefaults.standard.set(usePushToTalk, forKey: "usePushToTalk")
            updateRegistration()
        }
    }

    // CGEventTap for Fn key detection
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // State tracking (decided by reduceFnPushToTalk)
    private var fnState = FnPushToTalkState.idle

    private init() {
        // Default to push-to-talk ON
        self.usePushToTalk = UserDefaults.standard.object(forKey: "usePushToTalk") as? Bool ?? true
    }

    func register() {
        // Only register after permissions are likely granted
        // This prevents auto-triggering permission dialogs
        updateRegistration()
        KeyboardShortcuts.removeHandler(for: .pasteLast)
        KeyboardShortcuts.onKeyUp(for: .pasteLast) {
            Task { @MainActor in RecordingCoordinator.shared.pasteLast() }
        }
    }

    private func updateRegistration() {
        // Remove existing handlers
        removeEventTap()
        // onKeyDown appends handlers (KeyboardShortcuts 2.4), so drop the old one
        // before setupKeyboardShortcuts() adds it again; otherwise turning
        // push-to-talk off/on makes one press toggle twice.
        KeyboardShortcuts.removeHandler(for: .toggleRecording)
        KeyboardShortcuts.disable(.toggleRecording)

        if usePushToTalk {
            // Only setup event tap if accessibility is likely granted
            // This check is fast and doesn't show a dialog
            if AXIsProcessTrusted() {
                setupEventTap()
                logInfo("HotKey: Registered Fn push-to-talk mode")
            } else {
                logInfo("HotKey: Push-to-talk waiting for accessibility permission")
                // Re-armed by PermissionManager when it sees Accessibility granted
                // (app/workspace activation refresh or the Enable poll).
            }
        } else {
            setupKeyboardShortcuts()
            if let shortcut = KeyboardShortcuts.getShortcut(for: .toggleRecording) {
                logInfo("HotKey: Registered custom shortcut: \(shortcut)")
            }
        }
    }

    /// Re-register hotkeys (call after permissions change)
    func refreshRegistration() {
        updateRegistration()
    }

    /// Arm the Fn tap if push-to-talk is on, the tap is missing and Accessibility
    /// is now granted. Never tears down a live tap, so it is safe mid-recording.
    func refreshRegistrationIfNeeded() {
        guard usePushToTalk, eventTap == nil, AXIsProcessTrusted() else { return }
        logInfo("HotKey: Accessibility granted - arming Fn push-to-talk")
        updateRegistration()
    }

    private func removeEventTap() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
        fnState = .idle
    }

    // MARK: - CGEventTap for Fn Key Push-to-Talk

    private func setupEventTap() {
        // Event mask: flagsChanged for Fn, keyDown to notice Fn used as a modifier
        let eventMask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.keyDown.rawValue)

        // Create event tap
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: eventMask,
            callback: { (proxy, type, event, refcon) -> Unmanaged<CGEvent>? in
                guard let refcon = refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(refcon).takeUnretainedValue()
                return manager.handleCGEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            logError("HotKey: Failed to create CGEventTap")
            return
        }

        eventTap = tap

        // Add to run loop
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let source = runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }

        CGEvent.tapEnable(tap: tap, enable: true)
        logInfo("HotKey: CGEventTap created for Fn key")
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let fnEvent: FnPushToTalkEvent
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            // Events (possibly the Fn release) may have been dropped while disabled.
            let liveFlags = CGEventSource.flagsState(.combinedSessionState)
            fnEvent = .resync(fnPressed: liveFlags.contains(.maskSecondaryFn))
            logInfo("HotKey: CGEventTap re-enabled after \(type == .tapDisabledByTimeout ? "timeout" : "user input")")
        case .flagsChanged:
            let flags = event.flags
            // Check if ONLY Fn is pressed (no other modifiers)
            let otherModifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
            fnEvent = .flagsChanged(
                fnPressed: flags.contains(.maskSecondaryFn),
                hasOtherModifiers: !flags.intersection(otherModifiers).isEmpty
            )
        case .keyDown:
            fnEvent = .keyDown
        default:
            return Unmanaged.passUnretained(event)
        }

        let transition = reduceFnPushToTalk(fnState, fnEvent)
        fnState = transition.state

        switch transition.action {
        case .none:
            break
        case .start:
            post(.evaStartRecordingHotkey)
            logDebug("HotKey: Fn pressed - start recording")
        case .stop:
            post(.evaStopRecordingHotkey)
            logDebug("HotKey: Fn released - stop recording")
        case .cancel:
            post(.evaCancelRecording)
            logDebug("HotKey: Fn used with another key - cancel recording")
        }

        // Listen-only tap: the event always continues to its destination.
        return Unmanaged.passUnretained(event)
    }

    private func post(_ name: Notification.Name) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: name, object: nil)
        }
    }

    // MARK: - Custom Shortcut Mode

    private func setupKeyboardShortcuts() {
        if KeyboardShortcuts.getShortcut(for: .toggleRecording) == nil {
            KeyboardShortcuts.reset(.toggleRecording)
        }

        // updateRegistration() removed any earlier handler, so this is the only one.
        KeyboardShortcuts.onKeyDown(for: .toggleRecording) {
            NotificationCenter.default.post(name: .evaToggleRecordingHotkey, object: nil)
        }
    }

    // MARK: - Display

    var hotkeyDisplayString: String {
        if usePushToTalk {
            return "Hold Fn"
        } else if let shortcut = KeyboardShortcuts.getShortcut(for: .toggleRecording) {
            return "\(shortcut)"
        }
        return "Not set"
    }
}
