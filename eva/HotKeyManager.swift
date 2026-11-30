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

    // State tracking
    private var isFnKeyDown = false
    private var isRecording = false

    private init() {
        // Default to push-to-talk ON
        self.usePushToTalk = UserDefaults.standard.object(forKey: "usePushToTalk") as? Bool ?? true
    }

    func register() {
        // Only register after permissions are likely granted
        // This prevents auto-triggering permission dialogs
        updateRegistration()
    }

    private func updateRegistration() {
        // Remove existing handlers
        removeEventTap()
        KeyboardShortcuts.disable(.toggleRecording)

        if usePushToTalk {
            // Only setup event tap if accessibility is likely granted
            // This check is fast and doesn't show a dialog
            if AXIsProcessTrusted() {
                setupEventTap()
                logInfo("HotKey: Registered Fn push-to-talk mode")
            } else {
                logInfo("HotKey: Push-to-talk waiting for accessibility permission")
                // Will be re-registered when permission is granted (via app activation observer)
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

    private func removeEventTap() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
        isFnKeyDown = false
        isRecording = false
    }

    // MARK: - CGEventTap for Fn Key Push-to-Talk

    private func setupEventTap() {
        // Event mask: flagsChanged for Fn key
        let eventMask: CGEventMask = (1 << CGEventType.flagsChanged.rawValue)

        // Create event tap
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: { (proxy, type, event, refcon) -> Unmanaged<CGEvent>? in
                guard let refcon = refcon else {
                    return Unmanaged.passRetained(event)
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
        // Handle tap disabled by timeout
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passRetained(event)
        }

        guard type == .flagsChanged else {
            return Unmanaged.passRetained(event)
        }

        let flags = event.flags
        let fnPressed = flags.contains(.maskSecondaryFn)

        // Check if ONLY Fn is pressed (no other modifiers)
        let otherModifiers: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let hasOtherModifiers = !flags.intersection(otherModifiers).isEmpty

        if fnPressed && !hasOtherModifiers && !isFnKeyDown {
            // Fn key just pressed - start recording
            isFnKeyDown = true
            isRecording = true
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .evaStartRecordingHotkey, object: nil)
            }
            logDebug("HotKey: Fn pressed - start recording")
        } else if !fnPressed && isFnKeyDown {
            // Fn key released - stop recording
            isFnKeyDown = false
            if isRecording {
                isRecording = false
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .evaStopRecordingHotkey, object: nil)
                }
                logDebug("HotKey: Fn released - stop recording")
            }
        }

        // Pass through event (don't consume Fn key presses)
        return Unmanaged.passRetained(event)
    }

    // MARK: - Custom Shortcut Mode

    private func setupKeyboardShortcuts() {
        if KeyboardShortcuts.getShortcut(for: .toggleRecording) == nil {
            KeyboardShortcuts.reset(.toggleRecording)
        }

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
