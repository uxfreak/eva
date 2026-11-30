//
//  ContentView.swift
//  eva
//
//  PURPOSE: The menu-bar panel (spec §5.1): status, recent, two quick choices. Everything else
//           lives in Settings. Design: Eva-Identity.facet › Instrument › "Panel v2".
//

import AppKit
import Combine
import KeyboardShortcuts
import SwiftUI

struct ContentView: View {
    @ObservedObject private var permissions = PermissionManager.shared
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @ObservedObject private var history = HistoryStore.shared
    @ObservedObject private var gemini = GeminiTranscriber.shared
    @ObservedObject private var anthropic = AnthropicTranscriber.shared
    @EvaState private var choice: TranscriptionChoice = .geminiFast
    @EvaState private var mode: GeminiTranscriptionMode = .regular
    @EvaState private var language: TranscriptionLanguage = .auto
    @EvaState private var confirmingQuit = false
    @EvaState private var now = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            statusReadout
            if let problem { attentionCard(problem) }
            recent
            rule
            quickChoice("text", options: [(GeminiTranscriptionMode.regular, "as said"), (.smart, "tidied")],
                        selection: Binding(get: { mode }, set: { mode = $0; saveGeminiTranscriptionMode($0) }), width: 78)
            quickChoice("language", options: TranscriptionLanguage.quick.map { ($0, $0.name) },
                        selection: Binding(get: { language }, set: { language = $0; $0.save() }), width: 74)
            rule
            footer
        }
        .padding(16)
        .frame(width: 344)
        .faceplate(radius: 0)
        .onAppear(perform: load)
        .task { await permissions.refresh() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { now = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            choice = TranscriptionChoice.load()
        }
    }

    private func load() {
        choice = TranscriptionChoice.load()
        mode = loadGeminiTranscriptionMode()
        language = TranscriptionLanguage.load()
        confirmingQuit = false
    }

    // MARK: - Parts

    private var header: some View {
        HStack(spacing: 2) {
            EvaWordmark(size: 18)
            Spacer()
            EvaGrille().frame(width: 120, height: 18)
        }
    }

    private var rule: some View {
        Rectangle().fill(Instrument.rule).frame(height: 1)
    }

    private var hint: String {
        hotKeyManager.usePushToTalk ? "hold fn to talk" : "press \(hotKeyManager.hotkeyDisplayString.lowercased()) to talk"
    }

    private var statusReadout: some View {
        EvaReadout {
            HStack(spacing: 8) {
                EvaLED(state: problem == nil ? .ready : .attention)
                ReadoutText(problem?.readout ?? "ready")
                Spacer(minLength: 8)
                ReadoutText(choice.readoutName, muted: true, size: 11)
            }
            ReadoutText(problem?.hint ?? hint)
        }
    }

    // MARK: - Attention

    private enum Problem {
        case microphone, accessibility, geminiKey, claudeSignIn, codexSignIn

        var readout: String {
            switch self {
            case .microphone: "can\u{2019}t hear you yet"
            case .accessibility: "can\u{2019}t type yet"
            case .geminiKey, .claudeSignIn, .codexSignIn: "using on device"
            }
        }

        var hint: String {
            switch self {
            case .microphone: "allow the microphone"
            case .accessibility: "turn on accessibility"
            case .geminiKey: "no gemini key found"
            case .claudeSignIn: "claude sign-in needed"
            case .codexSignIn: "codex sign-in needed"
            }
        }

        var sentence: String {
            switch self {
            case .microphone: "Eva needs the microphone to hear you."
            case .accessibility: "Eva hears you but can\u{2019}t type into apps."
            case .geminiKey: "Gemini has no API key, so Eva transcribes on this Mac."
            case .claudeSignIn: "Claude isn\u{2019}t signed in, so Eva transcribes on this Mac."
            case .codexSignIn: "Codex isn\u{2019}t signed in, so Eva transcribes on this Mac."
            }
        }
    }

    private var problem: Problem? {
        if permissions.microphoneStatus == .denied || permissions.microphoneStatus == .notDetermined { return .microphone }
        if permissions.accessibilityStatus == .denied || permissions.accessibilityStatus == .notDetermined { return .accessibility }
        switch choice {
        case .geminiFast, .geminiRecorded: return gemini.hasCredential ? nil : .geminiKey
        case .claude: return anthropic.hasToken ? nil : .claudeSignIn
        case .codex: return CodexCredential.load() == nil ? .codexSignIn : nil
        case .onDevice: return nil
        }
    }

    private func fix(_ problem: Problem) {
        switch problem {
        case .microphone: Task { await permissions.requestMicrophone() }
        case .accessibility: permissions.requestAccessibility()
        case .geminiKey: gemini.refreshCredential()
        case .claudeSignIn: anthropic.refreshCredential(allowInteraction: true)
        case .codexSignIn: SettingsWindowController.shared.show()
        }
    }

    private func attentionCard(_ problem: Problem) -> some View {
        HStack(spacing: 10) {
            Text(problem.sentence)
                .font(Instrument.sans(12))
                .foregroundStyle(Instrument.attentionText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            EvaKey(label: "fix", kind: .primary, led: .light, width: 58) { fix(problem) }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Instrument.attention)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Instrument.attentionLine))
        )
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    // MARK: - Recent

    private var recent: some View {
        VStack(alignment: .leading, spacing: 8) {
            GroupHeading(title: "recent", note: "\(pasteLastShortcut) pastes last")
            let rows = Array(history.entries.prefix(3))
            if rows.isEmpty {
                Text("Nothing yet. Hold fn and say something.")
                    .font(Instrument.sans(12))
                    .foregroundStyle(Instrument.faint)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { Rectangle().fill(Instrument.ruleSoft).frame(height: 1) }
                        recentRow(entry)
                    }
                }
            }
            HStack(spacing: 6) {
                EvaKey(label: "paste last", width: 100) { RecordingCoordinator.shared.pasteLast(fromPanel: true) }
                    .disabled(history.lastSuccessful == nil)
                EvaKey(label: "retry", led: history.newestFailed == nil ? .off : .listening, width: 66) {
                    RecordingCoordinator.shared.retry(fromPanel: true)
                }
                .disabled(history.newestFailed == nil)
                Spacer()
                EvaKey(label: "history", width: 82) { HistoryWindowController.shared.show() }
            }
        }
    }

    private var pasteLastShortcut: String {
        KeyboardShortcuts.getShortcut(for: .pasteLast).map { "\($0)".lowercased() } ?? "ctrl opt v"
    }

    @ViewBuilder
    private func recentRow(_ entry: HistoryEntry) -> some View {
        let failed = entry.status == .failed
        Button {
            if failed { RecordingCoordinator.shared.retry(entry.id, fromPanel: true) }
        } label: {
            HStack(spacing: 8) {
                Group {
                    if failed { EvaLED(state: .writing, size: 5) } else { EvaLegend(age(of: entry), color: Instrument.faint) }
                }
                .frame(width: 22, alignment: .leading)
                Text(failed ? "Didn\u{2019}t go through \u{00B7} tap retry" : entry.text)
                    .font(Instrument.sans(12))
                    .foregroundStyle(failed ? Instrument.failedText : Instrument.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                EvaLegend(entry.appName ?? "", color: Instrument.faint)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(failed ? (entry.failureReason ?? "") : entry.text)
    }

    private func age(of entry: HistoryEntry) -> String {
        let seconds = max(0, now.timeIntervalSince(entry.date))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m" }
        if seconds < 86400 { return "\(Int(seconds / 3600))h" }
        return "\(Int(seconds / 86400))d"
    }

    // MARK: - Quick choices and footer

    private func quickChoice<V: Hashable>(_ title: String, options: [(V, String)], selection: Binding<V>, width: CGFloat) -> some View {
        HStack {
            EvaLegend(title)
            Spacer()
            EvaKeyGroup(options: options, selection: selection, keyWidth: width, height: 34)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if confirmingQuit {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Quit eva?").font(Instrument.sans(13, .semibold)).foregroundStyle(Instrument.ink)
                    Text("fn stops typing for you.").font(Instrument.sans(11)).foregroundStyle(Instrument.mute)
                }
                Spacer()
                EvaKey(label: "cancel", width: 70) { withAnimation(.easeOut(duration: 0.15)) { confirmingQuit = false } }
                EvaKey(label: "quit", kind: .primary, led: .light, width: 60) { NSApplication.shared.terminate(nil) }
            }
            .transition(.opacity)
        } else {
            HStack(spacing: 10) {
                EvaKey(label: "settings", width: 92) { SettingsWindowController.shared.show() }
                Spacer()
                EvaLegend("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")", color: Instrument.faint)
                EvaKey(label: "quit", width: 56) { withAnimation(.easeOut(duration: 0.15)) { confirmingQuit = true } }
            }
            .transition(.opacity)
        }
    }
}
