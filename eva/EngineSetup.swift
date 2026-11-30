//
//  EngineSetup.swift
//  eva
//
//  PURPOSE: Connect the chosen transcription engine without leaving Eva. Used by Settings and by
//           onboarding. Gemini: paste a key, Eva checks it with Google and keeps it in its own
//           Keychain item. Codex and Claude: Eva finds the existing sign-in on this Mac and says so.
//           On this Mac: nothing to set up.
//

import AppKit
import SwiftUI

struct EngineSetup: View {
    var choice: TranscriptionChoice
    @ObservedObject private var gemini = GeminiTranscriber.shared
    @ObservedObject private var anthropic = AnthropicTranscriber.shared

    var body: some View {
        switch choice {
        case .geminiFast, .geminiRecorded: GeminiKeySetup()
        case .codex: SignInStatus(
            signedIn: CodexCredential.load() != nil,
            yes: "codex sign-in found on this mac",
            no: "no codex sign-in found",
            help: "Open Codex and sign in with ChatGPT, or run `codex login` in Terminal. Eva picks it up by itself.",
            actionTitle: "open codex",
            action: openCodex)
        case .claude: SignInStatus(
            signedIn: anthropic.hasToken,
            yes: "claude code sign-in found",
            no: "no claude code sign-in found",
            help: "Sign in to Claude Code (run `claude` in Terminal), then press connect.",
            actionTitle: "connect",
            action: { anthropic.refreshCredential(allowInteraction: true) })
        case .onDevice:
            HStack(spacing: 8) {
                EvaLED(state: .ready)
                EvaLegend("nothing to set up \u{00B7} audio stays on this mac", color: Instrument.mute)
            }
        }
    }

    private func openCodex() {
        let candidates = ["/Applications/Codex.app", "/Applications/ChatGPT.app"]
        if let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else {
            NSWorkspace.shared.open(URL(string: "https://developers.openai.com/codex")!)
        }
    }
}

private struct SignInStatus: View {
    var signedIn: Bool
    var yes: String
    var no: String
    var help: String
    var actionTitle: String
    var action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                EvaLED(state: signedIn ? .ready : .attention)
                EvaLegend(signedIn ? yes : no, color: signedIn ? Instrument.mute : Instrument.attentionText)
                Spacer()
                if !signedIn { EvaKey(label: actionTitle, width: 96, height: 32, action: action) }
            }
            if !signedIn {
                Text(.init(help)).font(Instrument.sans(12)).foregroundStyle(Instrument.mute)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Paste a Gemini key: checked with Google, then kept in Eva's Keychain item.
struct GeminiKeySetup: View {
    @ObservedObject private var gemini = GeminiTranscriber.shared
    @EvaState private var draft = ""
    @EvaState private var checking = false
    @EvaState private var message: String?
    @EvaState private var replacing = false

    private var source: GeminiCredential.Source? { gemini.hasCredential ? gemini.credential?.source : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let source, !replacing {
                HStack(spacing: 8) {
                    EvaLED(state: .ready)
                    EvaLegend(source == .keychain ? "gemini key saved in your keychain" : "gemini key from GEMINI_API_KEY",
                              color: Instrument.mute)
                    Spacer()
                    if source == .keychain {
                        EvaKey(label: "replace", width: 76, height: 32) { replacing = true }
                        EvaKey(label: "remove", width: 72, height: 32) {
                            GeminiKeyStore.remove()
                            gemini.refreshCredential()
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    EvaReadout(padding: EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10)) {
                        SecureField("", text: $draft, prompt: Text("paste your gemini api key").foregroundColor(Instrument.readoutMute))
                            .textFieldStyle(.plain)
                            .font(Instrument.mono(11, .regular))
                            .foregroundStyle(Instrument.readoutText)
                            .onSubmit(save)
                    }
                    EvaKey(label: checking ? "checking" : "save", kind: .primary, led: checking ? .writing : .light,
                           width: 84, height: 34, action: save)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || checking)
                }
                HStack(spacing: 6) {
                    if let message {
                        EvaLegend(message, color: Instrument.attentionText)
                    } else {
                        Text("Free from Google AI Studio.").font(Instrument.sans(12)).foregroundStyle(Instrument.mute)
                    }
                    Spacer()
                    Button {
                        NSWorkspace.shared.open(URL(string: "https://aistudio.google.com/apikey")!)
                    } label: {
                        EvaLegend("get a key \u{2197}", color: Instrument.ink)
                    }
                    .buttonStyle(.plain)
                    if replacing {
                        Button { replacing = false; draft = ""; message = nil } label: { EvaLegend("cancel", color: Instrument.mute) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func save() {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !checking else { return }
        checking = true
        message = nil
        Task { @MainActor in
            let result = await checkGeminiKey(key)
            checking = false
            switch result {
            case .valid:
                if GeminiKeyStore.save(key) {
                    draft = ""
                    replacing = false
                    gemini.refreshCredential()
                    GeminiLiveTokenStore.shared.discard()
                    logInfo("Gemini key saved to Eva's Keychain item")
                } else {
                    message = "couldn\u{2019}t save to the keychain"
                }
            case .rejected:
                message = "google rejected this key"
            case .unreachable:
                message = "couldn\u{2019}t reach google; check the network"
            }
        }
    }
}

/// One transcription choice: a small key with its LED, the name, and one line on the trade-off.
struct EngineChoiceRow: View {
    var option: TranscriptionChoice
    var selected: Bool
    var compact = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                EvaLED(state: selected ? .listening : .off, size: 6)
                    .frame(width: 30, height: 30)
                    .background(keyCap(pressed: selected))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Text(option.title).font(Instrument.sans(14, selected ? .semibold : .medium)).foregroundStyle(Instrument.ink)
                        if option == .geminiFast { EvaLegend("default", color: selected ? Instrument.signal : Instrument.faint) }
                        if option == .codex { EvaLegend("unofficial", color: Instrument.faint) }
                    }
                    if !compact || selected {
                        Text(option.note).font(Instrument.sans(12)).foregroundStyle(Instrument.mute)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, compact ? 6 : 9)
            .padding(.horizontal, 10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.45) : .clear)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Color.black.opacity(0.1) : .clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func keyCap(pressed: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xD8D5CE), Color(hex: 0xB7B2A9)], startPoint: .top, endPoint: .bottom))
                .padding(.top, pressed ? 2 : 0)
                .shadow(color: .black.opacity(pressed ? 0.2 : 0.18), radius: pressed ? 0.5 : 1, y: pressed ? 1 : 2)
            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                .fill(LinearGradient(colors: pressed ? [Color(hex: 0xE4E1DA), Color(hex: 0xECE9E3)] : [.white, Color(hex: 0xEFEDE8)],
                                     startPoint: .top, endPoint: .bottom))
                .padding(EdgeInsets(top: pressed ? 4 : 2, leading: 2, bottom: pressed ? 3 : 5, trailing: 2))
        }
        .animation(.spring(response: 0.22, dampingFraction: 0.6), value: pressed)
    }
}
