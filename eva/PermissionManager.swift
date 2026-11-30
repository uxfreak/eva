//
//  PermissionManager.swift
//  eva
//
//  Centralized, reactive permission management using Combine
//  Replaces duplicate logic in OnboardingView and ContentView
//

import Foundation
import Combine
import AVFoundation
import AppKit

// MARK: - Permission Status

enum PermissionStatus: Equatable {
    case unknown        // Initial state, checking in progress
    case notDetermined  // Never asked
    case granted        // Access allowed
    case denied         // Explicitly denied
    case restricted     // System restricted (parental controls, MDM)

    var isGranted: Bool {
        self == .granted
    }

    var needsAction: Bool {
        switch self {
        case .notDetermined, .denied, .restricted:
            return true
        case .granted, .unknown:
            return false
        }
    }
}

// MARK: - Permission Manager

@MainActor
final class PermissionManager: ObservableObject {
    static let shared = PermissionManager()

    // MARK: - Published State

    @Published private(set) var microphoneStatus: PermissionStatus = .unknown
    @Published private(set) var accessibilityStatus: PermissionStatus = .unknown
    @Published private(set) var isCheckingPermissions: Bool = false

    // MARK: - Derived State

    var allGranted: Bool {
        microphoneStatus == .granted && accessibilityStatus == .granted
    }

    var needsOnboarding: Bool {
        !UserDefaults.standard.bool(forKey: "onboardingComplete")
    }

    var needsPermissions: Bool {
        microphoneStatus.needsAction || accessibilityStatus.needsAction
    }

    // MARK: - Private

    private var cancellables = Set<AnyCancellable>()
    private var accessibilityPollTimer: Timer?
    private var microphonePollTimer: Timer?
    private var helperConnection: HelperConnection { .shared }

    // MARK: - Initialization

    private init() {
        setupObservers()
        Task {
            await refresh()
        }
    }

    // MARK: - Observers

    private func setupObservers() {
        // Refresh when app becomes active (user may have changed settings)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    await self?.refresh()
                }
            }
            .store(in: &cancellables)

        // Eva is a menu-bar app and often never becomes active itself; the user
        // grants Accessibility in System Settings and then switches to another
        // app. Refresh on any app activation so a late grant arms the Fn tap.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    await self?.refresh()
                }
            }
            .store(in: &cancellables)

        // Refresh when any window becomes key (popover opened)
        NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    await self?.refresh()
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Refresh

    func refresh() async {
        isCheckingPermissions = true

        // Check microphone (synchronous, fast)
        let avStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        microphoneStatus = mapAVStatus(avStatus)

        // Check accessibility (async XPC call)
        let previousAccessibility = accessibilityStatus
        accessibilityStatus = await checkAccessibilityAsync()
        if accessibilityStatus == .granted {
            if previousAccessibility != .granted {
                logInfo("Accessibility permission granted (seen by refresh)")
            }
            // Arms the Fn tap only if it is missing; never disturbs a live one.
            HotKeyManager.shared.refreshRegistrationIfNeeded()
            stopAccessibilityPolling()
        }

        isCheckingPermissions = false

        logDebug("Permission refresh: mic=\(microphoneStatus), ax=\(accessibilityStatus)")
    }

    private func checkAccessibilityAsync() async -> PermissionStatus {
        await withCheckedContinuation { continuation in
            helperConnection.isAccessibilityTrusted { trusted in
                continuation.resume(returning: trusted ? .granted : .denied)
            }
        }
    }

    private func mapAVStatus(_ status: AVAuthorizationStatus) -> PermissionStatus {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .authorized:
            return .granted
        case .denied:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .unknown
        }
    }

    // MARK: - Request Methods

    func requestMicrophone() async {
        let currentStatus = AVCaptureDevice.authorizationStatus(for: .audio)

        if currentStatus == .notDetermined {
            // Use the official API - completion handler fires when user responds
            logInfo("Requesting microphone permission via AVCaptureDevice.requestAccess")
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            microphoneStatus = granted ? .granted : .denied
            logInfo("Microphone permission response: \(granted ? "granted" : "denied")")
        } else if currentStatus == .authorized {
            microphoneStatus = .granted
        } else {
            // Already denied, open settings and poll for changes
            openMicrophoneSettings()
            startMicrophonePolling()
        }
    }

    private func startMicrophonePolling() {
        // Poll every 1 second for 60 seconds (user may be in System Settings)
        microphonePollTimer?.invalidate()
        var attempts = 0
        microphonePollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            attempts += 1

            Task { @MainActor in
                guard let self = self else {
                    timer.invalidate()
                    return
                }

                let status = AVCaptureDevice.authorizationStatus(for: .audio)
                if status == .authorized {
                    self.microphoneStatus = .granted
                    timer.invalidate()
                    logInfo("Microphone permission granted (via polling)")
                } else if attempts >= 60 {
                    timer.invalidate()
                    logInfo("Microphone polling timed out")
                }
            }
        }
    }

    func requestAccessibility() {
        logInfo("Requesting accessibility permission")

        // Skip the system dialog - go directly to System Settings
        // The dialog just says "Open System Settings" anyway, so this is cleaner UX
        openAccessibilitySettings()

        // Start polling for changes (user has to manually enable)
        startAccessibilityPolling()
    }

    private func startAccessibilityPolling() {
        // Poll every 1 second for 60 seconds. Clicking Enable again restarts the
        // window instead of stacking another timer.
        stopAccessibilityPolling()
        var attempts = 0
        accessibilityPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            attempts += 1

            Task { @MainActor in
                guard let self = self else {
                    timer.invalidate()
                    return
                }
                guard self.accessibilityPollTimer === timer else { return }

                let status = await self.checkAccessibilityAsync()
                guard self.accessibilityPollTimer === timer else { return }
                if status == .granted {
                    self.accessibilityStatus = .granted
                    self.stopAccessibilityPolling()
                    logInfo("Accessibility permission granted")
                    // Arm the Fn tap now that we have permission
                    HotKeyManager.shared.refreshRegistrationIfNeeded()
                } else if attempts >= 60 {
                    self.stopAccessibilityPolling()
                    logInfo("Accessibility polling timed out")
                }
            }
        }
    }

    private func stopAccessibilityPolling() {
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = nil
    }

    // MARK: - Settings URLs

    func openMicrophoneSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Onboarding

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: "onboardingComplete")
        logInfo("Onboarding completed")
    }

    func resetOnboarding() {
        UserDefaults.standard.set(false, forKey: "onboardingComplete")
        logInfo("Onboarding reset")
    }
}
