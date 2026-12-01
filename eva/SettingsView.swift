//
//  SettingsView.swift
//  eva
//
//  PURPOSE: The settings window (spec §5.2): three plain groups; every row is a title, one line of
//           explanation and one control. Design: Eva-Identity.facet › Instrument › "Settings".
//

import AppKit
import KeyboardShortcuts
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @ObservedObject private var siriRemote = SiriRemoteInputManager.shared
    @ObservedObject private var audioInput = AudioInputDeviceManager.shared
    @ObservedObject private var gemini = GeminiTranscriber.shared
    @ObservedObject private var anthropic = AnthropicTranscriber.shared
    @ObservedObject private var history = HistoryStore.shared
    @EvaState private var choice: TranscriptionChoice = .geminiFast
    @EvaState private var mode: GeminiTranscriptionMode = .regular
    @EvaState private var language: TranscriptionLanguage = .auto
    @EvaState private var openAtLogin = false
    @EvaState private var sounds = true
    @EvaState private var followCursor = false
    @EvaState private var keepHistory = true
    @EvaState private var quietSpeakers = true
    var scrolls = true

    init(scrolls: Bool = true) {
        self.scrolls = scrolls
        _choice = EvaState(initialValue: TranscriptionChoice.load())
        _mode = EvaState(initialValue: loadGeminiTranscriptionMode())
        _language = EvaState(initialValue: TranscriptionLanguage.load())
        _openAtLogin = EvaState(initialValue: SMAppService.mainApp.status == .enabled)
        _sounds = EvaState(initialValue: FeedbackManager.shared.soundsEnabled)
        _followCursor = EvaState(initialValue: UserDefaults.standard.bool(forKey: "useFloatingOrb"))
        _keepHistory = EvaState(initialValue: HistoryStore.shared.isEnabled)
        _quietSpeakers = EvaState(initialValue: SystemAudioDucker.shared.isEnabled)
    }

    /// The system recorder field, or (in renders, which cannot draw it) a key showing the shortcut.
    @ViewBuilder
    private func recorder(_ name: KeyboardShortcuts.Name) -> some View {
        if scrolls {
            KeyboardShortcuts.Recorder(for: name).frame(width: 140)
        } else {
            EvaKey(label: shortcutLegend(name) ?? "none", width: 110) {}
        }
    }

    var body: some View {
        Group {
            if scrolls {
                ScrollView(.vertical, showsIndicators: false) { content }
            } else {
                content
            }
        }
        .onAppear(perform: load)
    }

    private var content: some View {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("settings")
                        .font(Instrument.sans(26, .semibold))
                        .tracking(-0.5)
                        .foregroundStyle(Instrument.ink)
                    Spacer()
                    EvaReadout(padding: EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)) {
                        HStack(spacing: 7) {
                            EvaLED(state: credentialReady ? .ready : .attention)
                            ReadoutText(credentialStatus, muted: true, size: 11)
                        }
                    }
                    .fixedSize()
                }
                .padding(.bottom, 4)

                group(1, "listening") {
                    row("Hold fn to talk", "Speak while fn is down; let go to type") {
                        EvaSwitchKey(label: hotKeyManager.usePushToTalk ? "on" : "off", isOn: $hotKeyManager.usePushToTalk)
                    }
                    divider
                    row("Toggle shortcut", "Press once to start, again to stop") {
                        recorder(.toggleRecording)
                    }
                    divider
                    row("Paste last", "Pastes your newest transcript anywhere") {
                        recorder(.pasteLast)
                    }
                    divider
                    row("Microphone", "Only Eva uses it; the Mac default stays") { microphonePicker }
                    divider
                    row("Siri Remote", siriRemote.isConnected ? "Hold Siri to dictate, Back cancels" : siriRemote.statusText) {
                        if siriRemote.statusText == "Allow Input Monitoring" {
                            EvaKey(label: "allow", width: 64) { siriRemote.openInputMonitoringSettings() }
                        } else {
                            EvaSwitchKey(label: siriRemote.isEnabled ? "on" : "off", isOn: $siriRemote.isEnabled)
                        }
                    }
                }

                group(2, "transcription") {
                    VStack(spacing: 2) {
                        ForEach(TranscriptionChoice.allCases) { option in
                            EngineChoiceRow(option: option, selected: choice == option) {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { choice = option }
                                option.save()
                                if option == .geminiFast || option == .geminiRecorded { gemini.refreshCredential() }
                            }
                        }
                    }
                    EngineSetup(choice: choice)
                        .padding(EdgeInsets(top: 10, leading: 10, bottom: 14, trailing: 10))
                    divider
                    row("Text", "As said keeps your words; tidied fixes fillers and punctuation") {
                        EvaKeyGroup(options: [(GeminiTranscriptionMode.regular, "as said"), (.smart, "tidied")],
                                    selection: Binding(get: { mode }, set: { mode = $0; saveGeminiTranscriptionMode($0) }),
                                    keyWidth: 78)
                    }
                    divider
                    row("Language", "What you speak; auto detects it") {
                        HStack(spacing: 6) {
                            EvaKeyGroup(options: TranscriptionLanguage.quick.map { ($0, $0.name) },
                                        selection: Binding(get: { language }, set: { language = $0; $0.save() }),
                                        keyWidth: 74)
                            moreLanguages
                        }
                    }
                }

                group(3, "general") {
                    row("Open at login", nil) {
                        EvaSwitchKey(label: openAtLogin ? "on" : "off",
                                     isOn: Binding(get: { openAtLogin }, set: { openAtLogin = $0; setOpenAtLogin($0) }))
                    }
                    divider
                    row("Sounds", "A soft click on press and release") {
                        EvaSwitchKey(label: sounds ? "on" : "off",
                                     isOn: Binding(get: { sounds }, set: { sounds = $0; FeedbackManager.shared.soundsEnabled = $0 }))
                    }
                    divider
                    row("Follow cursor", "Show the readout by your text instead of the notch (beta)") {
                        EvaSwitchKey(label: followCursor ? "on" : "off",
                                     isOn: Binding(get: { followCursor }, set: {
                                         followCursor = $0
                                         UserDefaults.standard.set($0, forKey: "useFloatingOrb")
                                     }))
                    }
                    divider
                    row("Quiet speakers while you talk", "When a call or video is playing, turns the speakers down while fn is held so it doesn\u{2019}t leak into the mic. Headphones are left alone.") {
                        EvaSwitchKey(label: quietSpeakers ? "on" : "off",
                                     isOn: Binding(get: { quietSpeakers }, set: {
                                         quietSpeakers = $0
                                         UserDefaults.standard.set($0, forKey: SystemAudioDucker.settingKey)
                                     }))
                    }
                    divider
                    row("Keep history", "Last 30 days, on this Mac only") {
                        EvaSwitchKey(label: keepHistory ? "on" : "off",
                                     isOn: Binding(get: { keepHistory }, set: { keepHistory = $0; history.isEnabled = $0 }))
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 26)
    }

    private func load() {
        choice = TranscriptionChoice.load()
        mode = loadGeminiTranscriptionMode()
        language = TranscriptionLanguage.load()
        openAtLogin = SMAppService.mainApp.status == .enabled
        sounds = FeedbackManager.shared.soundsEnabled
        followCursor = UserDefaults.standard.bool(forKey: "useFloatingOrb")
        keepHistory = history.isEnabled
        audioInput.refresh()
    }

    // MARK: - Credential readout

    private var credentialReady: Bool {
        switch choice {
        case .geminiFast, .geminiRecorded: gemini.hasCredential
        case .claude: anthropic.hasToken
        case .codex: CodexCredential.load() != nil
        case .onDevice: true
        }
    }

    private var credentialStatus: String {
        switch choice {
        case .geminiFast, .geminiRecorded: gemini.hasCredential ? "gemini key loaded" : "no gemini key"
        case .claude: anthropic.hasToken ? "claude signed in" : "claude not signed in"
        case .codex: CodexCredential.load() != nil ? "codex signed in" : "codex not signed in"
        case .onDevice: "nothing leaves this mac"
        }
    }

    // MARK: - Layout pieces

    private var divider: some View {
        Rectangle().fill(Instrument.ruleSoft).frame(height: 1)
    }

    private func group<Rows: View>(_ number: Int, _ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(spacing: 0) {
            Rectangle().fill(Instrument.rule).frame(height: 1)
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    EvaLegend(String(format: "%02d", number), color: Instrument.faint)
                    Text(title).font(Instrument.sans(15, .semibold)).foregroundStyle(Instrument.ink)
                }
                .frame(width: 120, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) { rows() }
            }
            .padding(.vertical, 18)
        }
    }

    private func row<Control: View>(_ title: String, _ note: String?, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Instrument.sans(14, .medium)).foregroundStyle(Instrument.ink)
                if let note {
                    Text(note).font(Instrument.sans(12)).foregroundStyle(Instrument.mute)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
        .padding(.vertical, 10)
    }

    private var microphonePicker: some View {
        Menu {
            Button("System Default") { audioInput.selectedDeviceUID = AudioInputDeviceManager.systemDefaultID }
            ForEach(audioInput.devices) { device in
                Button(device.name) { audioInput.selectedDeviceUID = device.id }
            }
        } label: {
            EvaReadout(padding: EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)) {
                HStack {
                    ReadoutText(selectedMicrophoneName.lowercased(), size: 11)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Instrument.readoutMute)
                }
            }
            .frame(width: 200)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var selectedMicrophoneName: String {
        audioInput.devices.first { $0.id == audioInput.selectedDeviceUID }?.name ?? "system default"
    }

    private var moreLanguages: some View {
        Menu {
            ForEach(TranscriptionLanguage.all.dropFirst(TranscriptionLanguage.quick.count)) { option in
                Button(option.name.capitalized) { language = option; option.save() }
            }
        } label: {
            Text(TranscriptionLanguage.quick.contains(language) ? "more" : language.name)
        }
        .menuStyle(.button)
        .buttonStyle(EvaKeyStyle(latched: !TranscriptionLanguage.quick.contains(language),
                                 led: TranscriptionLanguage.quick.contains(language) ? .off : .listening, minWidth: 74, height: 34))
        .menuIndicator(.hidden)
        .frame(width: 74)
    }

    private func setOpenAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            logError("Open at login change failed: \(error)")
        }
    }
}
