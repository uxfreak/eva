//
//  ContentView.swift
//  eva
//
//  Settings Panel - Standalone Local Version
//

import SwiftUI
import AppKit
import KeyboardShortcuts
import AVFoundation
import ServiceManagement

struct ContentView: View {
    @ObservedObject private var permissions = PermissionManager.shared
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @ObservedObject private var siriRemote = SiriRemoteInputManager.shared
    @ObservedObject private var audioInput = AudioInputDeviceManager.shared
    @EvaState private var showQuitConfirmation = false
    @EvaState private var launchAtStartup = false
    @EvaState private var soundsEnabled = true
    @EvaState private var useFloatingOrb = false
    @EvaState private var useStreamingTranscription = false
    @EvaState private var transcriptionBackend: TranscriptionBackend = .local
    @EvaState private var geminiTranscriptionMode: GeminiTranscriptionMode = .regular
    @EvaState private var geminiTranscriptionTransport: GeminiTranscriptionTransport = .live
    @ObservedObject private var anthropic = AnthropicTranscriber.shared
    @ObservedObject private var gemini = GeminiTranscriber.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            headerView
                .padding(.bottom, 28)

            // Main Content
            mainContentView

            // Footer with top spacing
            footerView
                .padding(.top, 24)
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(width: 280)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(GlassBackgroundModifier())
        .alert("Quit eva?", isPresented: $showQuitConfirmation) {
            Button("Cancel", role: .cancel) { }
            Button("Quit", role: .destructive) {
                NSApplication.shared.terminate(nil)
            }
        } message: {
            Text("Are you sure you want to quit eva?")
        }
        .onAppear {
            checkSettings()
        }
        .task {
            await permissions.refresh()
        }
    }

    private func checkSettings() {
        checkLaunchAtStartup()
        soundsEnabled = FeedbackManager.shared.soundsEnabled
        useFloatingOrb = UserDefaults.standard.bool(forKey: "useFloatingOrb")
        useStreamingTranscription = UserDefaults.standard.bool(forKey: "useStreamingTranscription")
        transcriptionBackend = loadTranscriptionBackend()
        geminiTranscriptionMode = loadGeminiTranscriptionMode()
        geminiTranscriptionTransport = loadGeminiTranscriptionTransport()
        audioInput.refresh()
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(spacing: 14) {
            EvaLogoShape()
                .fill(EvaColors.logoGradient)
                .frame(width: 32, height: 32)
                .frame(width: 48, height: 48)
                .background(
                    Circle()
                        .fill(EvaColors.midnightViolet)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("eva")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)

                Text("voice → text")
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    // MARK: - Main Content

    private var mainContentView: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Permissions (only show if something is missing)
            if permissions.needsPermissions {
                VStack(alignment: .leading, spacing: 8) {
                    sectionLabel("PERMISSIONS")
                    permissionsView
                }
            }

            // Model Status
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("MODEL")
                modelStatusView
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("INPUT")
                audioInputView
            }

            // Hotkey
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("HOTKEY")
                hotkeyField
            }

            // Settings
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("SETTINGS")
                settingsView
            }
        }
    }

    // MARK: - Settings View

    private var settingsView: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Launch at startup")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Toggle("", isOn: $launchAtStartup)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .onChange(of: launchAtStartup) { _, newValue in
                        setLaunchAtStartup(newValue)
                    }
            }
            .padding(.vertical, 8)

            Divider()
                .opacity(0.3)

            HStack {
                Text("Sound feedback")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Toggle("", isOn: $soundsEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .onChange(of: soundsEnabled) { _, newValue in
                        FeedbackManager.shared.soundsEnabled = newValue
                    }
            }
            .padding(.vertical, 8)

            Divider()
                .opacity(0.3)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Follow cursor")
                        .font(.system(size: 12, weight: .medium))
                    Text("Experimental")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $useFloatingOrb)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .onChange(of: useFloatingOrb) { _, newValue in
                        UserDefaults.standard.set(newValue, forKey: "useFloatingOrb")
                    }
            }
            .padding(.vertical, 8)

            Divider()
                .opacity(0.3)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Transcription")
                        .font(.system(size: 12, weight: .medium))
                    Text(transcriptionBackend == .local
                         ? "On-device SpeechAnalyzer"
                         : "Cloud transcription")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("", selection: $transcriptionBackend) {
                    ForEach(TranscriptionBackend.allCases) { backend in
                        Text(backend.title).tag(backend)
                    }
                }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                    .frame(width: 100)
                    .onChange(of: transcriptionBackend) { _, newValue in
                        saveTranscriptionBackend(newValue)
                        if newValue == .anthropic {
                            anthropic.refreshCredential(allowInteraction: true)
                        } else if newValue == .gemini {
                            gemini.refreshCredential()
                        }
                    }
            }
            .padding(.vertical, 8)

            if transcriptionBackend == .gemini {
                Divider()
                    .opacity(0.3)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gemini delivery")
                            .font(.system(size: 12, weight: .medium))
                        Text(geminiTranscriptionTransport.detail)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $geminiTranscriptionTransport) {
                        ForEach(GeminiTranscriptionTransport.allCases) { transport in
                            Text(transport.title).tag(transport)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                    .frame(width: 100)
                    .onChange(of: geminiTranscriptionTransport) { _, newValue in
                        saveGeminiTranscriptionTransport(newValue)
                    }
                }
                .padding(.vertical, 8)

                Divider()
                    .opacity(0.3)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Gemini mode")
                            .font(.system(size: 12, weight: .medium))
                        Text(geminiTranscriptionMode == .regular
                             ? "Preserves what you said"
                             : "Cleans up and formats speech")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $geminiTranscriptionMode) {
                        ForEach(GeminiTranscriptionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                    .frame(width: 100)
                    .onChange(of: geminiTranscriptionMode) { _, newValue in
                        saveGeminiTranscriptionMode(newValue)
                    }
                }
                .padding(.vertical, 8)
            }

            if transcriptionBackend == .anthropic && !anthropic.hasToken {
                Button("Authorize Claude Code credential") {
                    anthropic.refreshCredential(allowInteraction: true)
                }
                .font(.system(size: 10, weight: .semibold))
                .buttonStyle(.link)
                .padding(.bottom, 8)
            }

            if transcriptionBackend == .gemini && !gemini.hasCredential {
                Button("Refresh Gemini API key") {
                    gemini.refreshCredential()
                }
                .font(.system(size: 10, weight: .semibold))
                .buttonStyle(.link)
                .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 12)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func setLaunchAtStartup(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
                logInfo("Registered for launch at startup")
            } else {
                try SMAppService.mainApp.unregister()
                logInfo("Unregistered from launch at startup")
            }
        } catch {
            logError("Failed to set launch at startup: \(error)")
        }
    }

    private func checkLaunchAtStartup() {
        launchAtStartup = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Permissions View

    private var permissionsView: some View {
        VStack(spacing: 6) {
            permissionRow(
                title: "Microphone",
                icon: "mic.fill",
                status: permissions.microphoneStatus,
                action: {
                    Task {
                        await permissions.requestMicrophone()
                    }
                }
            )

            permissionRow(
                title: "Accessibility",
                icon: "accessibility",
                status: permissions.accessibilityStatus,
                action: permissions.requestAccessibility
            )
        }
        .padding(10)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        )
    }

    private func permissionRow(title: String, icon: String, status: PermissionStatus, action: @escaping () -> Void) -> some View {
        let isGranted = status == .granted

        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isGranted ? EvaColors.granted : EvaColors.pending)
                .frame(width: 20)

            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)

            Spacer()

            if permissions.isCheckingPermissions && status == .unknown {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 14, height: 14)
            } else if isGranted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(EvaColors.granted)
            } else {
                Button("Enable") {
                    action()
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(EvaColors.midnightViolet)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(EvaColors.accentGradient, in: RoundedRectangle(cornerRadius: 5))
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Section Label

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(.secondary)
            .tracking(1.2)
    }

    // MARK: - Model Status View

    private var selectedProviderIsReady: Bool {
        switch transcriptionBackend {
        case .local: return true
        case .anthropic: return anthropic.hasToken
        case .gemini: return gemini.hasCredential
        }
    }

    private var selectedProviderStatus: String {
        switch transcriptionBackend {
        case .local: return "Ready"
        case .anthropic: return anthropic.statusText
        case .gemini: return gemini.statusText
        }
    }

    private var selectedProviderDetail: String {
        switch transcriptionBackend {
        case .local:
            return "SpeechAnalyzer (local)"
        case .anthropic:
            return "Anthropic Cloud (Nova 3)"
        case .gemini:
            return "Gemini 3.5 • \(geminiTranscriptionTransport.title) • \(geminiTranscriptionMode.title)"
        }
    }

    private var modelStatusView: some View {
        HStack(spacing: 10) {
            Image(systemName: transcriptionBackend == .local ? "checkmark.circle.fill" : "cloud.fill")
                .font(.system(size: 14))
                .foregroundStyle(selectedProviderIsReady ? EvaColors.granted : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(selectedProviderStatus)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.primary)
                Text(selectedProviderDetail)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        )
    }

    // MARK: - Hotkey Field

    private var audioInputView: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Microphone", selection: $audioInput.selectedDeviceUID) {
                Text("System Default").tag(AudioInputDeviceManager.systemDefaultID)
                ForEach(audioInput.devices) { device in
                    Text(device.name).tag(device.id)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.small)

            Text("Used by Eva only; the Mac default is unchanged.")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        )
    }

    // MARK: - Hotkey Field

    private var hotkeyField: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Siri Remote")
                        .font(.system(size: 12, weight: .medium))
                    Text(siriRemote.statusText)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(siriRemote.isConnected ? EvaColors.granted : .secondary)
                    if siriRemote.isConnected {
                        Text("Hold Siri to dictate · Back cancels")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer()
                if siriRemote.statusText == "Allow Input Monitoring" {
                    Button("Allow") {
                        siriRemote.openInputMonitoringSettings()
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .buttonStyle(.link)
                }
                Toggle("", isOn: $siriRemote.isEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            .padding(.vertical, 8)

            Divider()
                .opacity(0.3)

            // Push-to-talk toggle
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Push to talk")
                        .font(.system(size: 12, weight: .medium))
                    Text("Hold Fn key to record")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: $hotKeyManager.usePushToTalk)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            .padding(.vertical, 8)

            // Show custom shortcut when push-to-talk is OFF
            if !hotKeyManager.usePushToTalk {
                Divider()
                    .opacity(0.3)

                HStack {
                    Text("Shortcut")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    KeyboardShortcuts.Recorder(for: .toggleRecording)
                        .controlSize(.small)
                        .focusable(false)
                }
                .padding(.vertical, 8)
            }
        }
        .padding(.horizontal, 12)
        .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(.primary.opacity(0.06), lineWidth: 1)
        )
    }

    // MARK: - Footer

    private var footerView: some View {
        HStack(spacing: 6) {
            Text(siriRemote.isEnabled && siriRemote.isConnected
                 ? "Hold Siri or \(hotKeyManager.hotkeyDisplayString)"
                 : hotKeyManager.hotkeyDisplayString)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.primary.opacity(0.6))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(EvaColors.accentGradient.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))

            Text("to record")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)

            Spacer()

            Button {
                showQuitConfirmation = true
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(.primary.opacity(0.05), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Glass Background Modifier

struct GlassBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16))
        } else {
            content
                .background {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.ultraThinMaterial)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(.white.opacity(0.2), lineWidth: 0.5)
                        )
                }
        }
    }
}
