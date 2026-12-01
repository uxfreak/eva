//
//  evaApp.swift
//  eva
//
//  Created by Kasa on 08/12/25.
//

import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarController?
    private var recordingCoordinator: RecordingCoordinator?
    private var healthCheckTimer: Timer?
    private var thermalObserver: NSObjectProtocol?
    private var memoryPressureSource: DispatchSourceMemoryPressure?
    private var warmUpTask: Task<Void, Never>?
    private let launchTime = Date()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // This must run before the logger or any settings-backed singleton is
        // initialized so the first non-sandboxed launch sees the migrated state.
        let migration = LegacySandboxMigration.runIfNeeded()

        // Eva is a menu-bar utility. Accessory mode keeps it out of the Dock
        // while still allowing onboarding and settings windows to become key.
        NSApp.setActivationPolicy(.accessory)

        // Initialize logging first
        EvaLogger.shared.installCrashHandlers()
        logInfo("══════════════════════════════════════════")
        logInfo("Eva app starting")
        logInfo("Version: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown")")
        logInfo("Build: \(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown")")
        logInfo("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        logInfo("Memory: \(getMemoryUsageMB()) MB")
        logInfo("Thermal: \(EvaLogger.shared.thermalStateString(ProcessInfo.processInfo.thermalState))")
        logInfo("Cores: \(ProcessInfo.processInfo.activeProcessorCount)/\(ProcessInfo.processInfo.processorCount)")
        logInfo("RAM: \(ProcessInfo.processInfo.physicalMemory / 1024 / 1024) MB")
        logInfo("Sandbox: \(isSandboxed() ? "yes" : "no")")
        logInfo("Log file: \(EvaLogger.shared.logFilePath)")
        if migration.migrated {
            logInfo("Legacy sandbox migration complete: preferences=\(migration.preferencesCopied), logs=\(migration.logsCopied), backup=\(migration.containerBackupPath ?? "none")")
        }
        for warning in migration.warnings {
            logWarning("Legacy sandbox migration: \(warning)")
        }
        logInfo("══════════════════════════════════════════")

        LaunchAtStartupRegistrationRepair.runIfNeeded()
        Instrument.registerFonts()
        if UIGallery.runIfRequested() {
            NSApp.terminate(nil)
            return
        }

        // Monitor thermal state changes
        thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            let state = ProcessInfo.processInfo.thermalState
            let stateStr = EvaLogger.shared.thermalStateString(state)
            let memory = getMemoryUsageMB()
            logWarning("THERMAL STATE CHANGED: \(stateStr), memory=\(memory)MB")
            if state == .critical {
                logFault("THERMAL CRITICAL — system may kill processes")
            }
            _ = self // prevent unused warning
        }

        startMemoryPressureMonitoring()

        statusBarController = StatusBarController()
        logInfo("StatusBarController initialized")

        HotKeyManager.shared.register()
        logInfo("HotKeyManager registered")

        SiriRemoteInputManager.shared.start()
        logInfo("SiriRemoteInputManager registered")

        recordingCoordinator = RecordingCoordinator.shared
        logInfo("RecordingCoordinator initialized")

        OnboardingWindowController.shared.showIfNeeded()
        logInfo("OnboardingWindowController checked")

        scheduleSpeechWarmUp()

        startHealthCheck(interval: 30.0)

        logInfo("Eva app initialized successfully")
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemAudioDucker.shared.restoreNow()
        let uptime = Date().timeIntervalSince(launchTime)
        let thermal = EvaLogger.shared.thermalStateString(ProcessInfo.processInfo.thermalState)
        logInfo("══════════════════════════════════════════")
        logInfo("Eva app terminating")
        logInfo("Uptime: \(String(format: "%.1f", uptime))s")
        logInfo("Final memory: \(getMemoryUsageMB()) MB")
        logInfo("Final thermal: \(thermal)")
        logInfo("══════════════════════════════════════════")
        healthCheckTimer?.invalidate()
        warmUpTask?.cancel()
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
        recordingCoordinator?.shutdown()
        SiriRemoteInputManager.shared.stop()
        AnthropicTranscriber.shared.cancel()
        LocalTranscriber.shared.releaseWarmResources(reason: "application terminating")
        if let observer = thermalObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        EvaLogger.shared.markCleanShutdown()
    }

    private func scheduleSpeechWarmUp() {
        warmUpTask?.cancel()

        // Skip Apple's model only when the selected cloud backend is actually
        // ready. Missing cloud credentials resolve to local transcription.
        let requestedBackend = loadTranscriptionBackend()
        let resolution = resolveTranscriptionBackend(
            requested: requestedBackend,
            hasAnthropicCredential: AnthropicTranscriber.shared.hasToken,
            hasGeminiCredential: GeminiTranscriber.shared.hasCredential
        )
        guard resolution.selected == .local else {
            logInfo("SpeechAnalyzer warm-up skipped while \(resolution.selected.title) is selected")
            return
        }

        warmUpTask = Task(priority: .utility) {
            // Let launch, onboarding, and permission checks settle first.
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }

            let processInfo = ProcessInfo.processInfo
            guard processInfo.thermalState != .serious,
                  processInfo.thermalState != .critical,
                  !processInfo.isLowPowerModeEnabled else {
                logInfo("SpeechAnalyzer warm-up deferred due to system conditions")
                return
            }

            let activity = processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical],
                reason: "Preparing Eva speech transcription"
            )
            defer { processInfo.endActivity(activity) }
            await LocalTranscriber.shared.warmUp()
        }
    }

    private func startMemoryPressureMonitoring() {
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main
        )
        source.setEventHandler { [weak self, weak source] in
            guard let self, let source else { return }
            let event = source.data
            let level = event.contains(.critical) ? "critical" : "warning"
            logWarning("System memory pressure: \(level), Eva memory=\(getMemoryUsageMB())MB")

            self.warmUpTask?.cancel()
            self.warmUpTask = nil
            LocalTranscriber.shared.releaseWarmResources(reason: "system memory pressure \(level)")
        }
        source.resume()
        memoryPressureSource = source
    }

    private func startHealthCheck(interval: TimeInterval) {
        healthCheckTimer?.invalidate()
        healthCheckTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let uptime = Date().timeIntervalSince(self.launchTime)
            let memory = getMemoryUsageMB()
            let thermal = EvaLogger.shared.thermalStateString(ProcessInfo.processInfo.thermalState)
            let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled ? "yes" : "no"
            logInfo("Health: uptime=\(String(format: "%.0f", uptime))s, memory=\(memory)MB, thermal=\(thermal), lowPower=\(lowPower)")
        }
    }

    private func isSandboxed() -> Bool {
        let env = ProcessInfo.processInfo.environment
        return env["APP_SANDBOX_CONTAINER_ID"] != nil
    }
}

/// Get current memory usage in MB
private func getMemoryUsageMB() -> Int {
    var info = mach_task_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
            task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Int(info.resident_size / 1024 / 1024) : 0
}

@main
struct evaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            ContentView()
        }
    }
}
