//
//  OnboardingView.swift
//  eva
//
//  PURPOSE: Setup in three steps (spec §5.3): welcome, two switches (microphone, accessibility),
//           try it. Design: Eva-Identity.facet › Instrument › onboarding.
//  NOTE: The try-it field is a real text field in Eva's window, so the first dictation pastes into it.
//

import AppKit
import Combine
import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case welcome = 0
    case permissions = 1
    case engine = 2
    case ready = 3
}

struct OnboardingView: View {
    @ObservedObject private var permissions = PermissionManager.shared
    @Binding var isOnboardingComplete: Bool
    @EvaState private var step: OnboardingStep = .welcome

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            stepper
            Group {
                switch step {
                case .welcome: WelcomeStep { go(.permissions) }
                case .permissions: PermissionsStep(permissions: permissions) { go(.engine) }
                case .engine: EngineStep { go(.ready) }
                case .ready:
                    ReadyStep {
                        permissions.completeOnboarding()
                        isOnboardingComplete = true
                    }
                }
            }
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(x: 24)), removal: .opacity.combined(with: .offset(x: -24))))
            .id(step)
        }
        .padding(.horizontal, 36)
        .padding(.bottom, 30)
        .task { await permissions.refresh() }
    }

    private var stepper: some View {
        HStack(spacing: 6) {
            EvaLegend(String(format: "%02d", step.rawValue + 1), color: Instrument.ink)
            EvaLegend("/ 04", color: Instrument.faint)
            Spacer()
            HStack(spacing: 4) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Capsule().fill(item == step ? Instrument.signal : Color(hex: 0xC8C3BA))
                        .frame(width: item == step ? 16 : 6, height: 4)
                }
            }
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: step)
        }
        .padding(.bottom, 22)
    }

    private func go(_ next: OnboardingStep) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { step = next }
    }
}

// MARK: - The big key

/// The signal keycap from the icon, drawn live: it presses while fn is held and its LED lights.
struct BigKeycap: View {
    var legend: String
    var pressed: Bool
    var size: CGFloat = 200

    var body: some View {
        let s = size / 580
        let drop: CGFloat = pressed ? 14 * s : 0
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 128 * s, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xEE551C), Color(hex: 0xB0370A)], startPoint: .top, endPoint: .bottom))
                .frame(width: 580 * s, height: 590 * s - drop)
                .offset(y: drop)
                .shadow(color: Color(hex: 0x4A1A06).opacity(pressed ? 0.3 : 0.44), radius: (pressed ? 30 : 46) * s, y: (pressed ? 18 : 44) * s)
                .shadow(color: .black.opacity(0.22), radius: 6 * s, y: 8 * s)
            RoundedRectangle(cornerRadius: 100 * s, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xFF9160), Color(hex: 0xFF5F24)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 100 * s, style: .continuous).strokeBorder(Color(hex: 0xFFD2B8).opacity(0.4), lineWidth: 4 * s))
                .overlay(
                    Ellipse()
                        .fill(RadialGradient(colors: [.white.opacity(0.19), .clear], center: .center, startRadius: 0, endRadius: 220 * s))
                        .frame(width: 440 * s, height: 330 * s)
                        .offset(y: -50 * s)
                )
                .frame(width: 500 * s, height: 480 * s)
                .offset(x: 40 * s, y: 20 * s + drop)
            Text(legend)
                .font(Instrument.sans(84 * s, .semibold))
                .foregroundStyle(Color(hex: 0xFFF5EE))
                .offset(x: 84 * s, y: 50 * s + drop)
            Circle()
                .fill(pressed ? Color(hex: 0xFFF8E2) : Color(hex: 0xA1380F))
                .frame(width: 40 * s, height: 40 * s)
                .shadow(color: pressed ? Color(hex: 0xFFE6A0) : .clear, radius: 22 * s)
                .offset(x: 460 * s, y: 60 * s + drop)
        }
        .frame(width: 580 * s, height: 590 * s, alignment: .topLeading)
        .animation(pressed ? .easeOut(duration: 0.11) : .spring(response: 0.26, dampingFraction: 0.55), value: pressed)
        .accessibilityHidden(true)
    }
}

private func heading(_ text: String) -> some View {
    Text(text)
        .font(Instrument.sans(30, .semibold))
        .tracking(-0.6)
        .foregroundStyle(Instrument.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
}

private func bodyText(_ text: String) -> some View {
    Text(text)
        .font(Instrument.sans(14))
        .lineSpacing(3)
        .foregroundStyle(Color(hex: 0x4B4842))
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
}

// MARK: - 01 Welcome

struct WelcomeStep: View {
    var onContinue: () -> Void
    @ObservedObject private var readout = DictationReadout.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                EvaGrille()
                BigKeycap(legend: "fn", pressed: readout.state == .listening, size: 190)
                    .padding(.top, 18)
            }
            .frame(height: 230)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            heading("hold fn. speak. let go.").padding(.top, 24)
            bodyText("Eva types what you say wherever your cursor is, in any app. The microphone is only on while fn is down.")
                .padding(.top, 10)
            Spacer()
            HStack {
                EvaLegend("about 1 minute to set up", color: Instrument.faint)
                Spacer()
                EvaKey(label: "get started", kind: .primary, led: .light, width: 132, height: 46, action: onContinue)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

// MARK: - 02 Permissions

struct PermissionsStep: View {
    @ObservedObject var permissions: PermissionManager
    var onContinue: () -> Void
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var micOn: Bool { permissions.microphoneStatus == .granted }
    private var accessOn: Bool { permissions.accessibilityStatus == .granted }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("two switches to turn on")
            bodyText("Eva needs to hear you, and to type for you. Press each key; macOS asks once.").padding(.top, 10)
            VStack(spacing: 0) {
                row(1, "Microphone", "Hears you only while fn is held", on: micOn) {
                    Task { await permissions.requestMicrophone() }
                }
                Rectangle().fill(Instrument.rule).frame(height: 1)
                row(2, "Accessibility", "Types the words where your cursor is. Opens System Settings: turn Eva on there.", on: accessOn) {
                    permissions.requestAccessibility()
                }
            }
            .padding(.top, 20)
            EvaReadout {
                HStack(spacing: 7) {
                    EvaLED(state: micOn ? .ready : .off)
                    ReadoutText("mic")
                    ReadoutText(micOn ? "on" : "off", muted: true)
                    Spacer().frame(width: 18)
                    EvaLED(state: accessOn ? .ready : .off)
                    ReadoutText("access")
                    ReadoutText(accessOn ? "on" : "off", muted: true)
                }
            }
            .padding(.top, 16)
            Spacer()
            HStack {
                if micOn && accessOn {
                    EvaLegend("all set")
                } else {
                    Button(action: onContinue) { EvaLegend("skip for now") }.buttonStyle(.plain)
                }
                Spacer()
                EvaKey(label: "continue", kind: micOn && accessOn ? .primary : .plain, led: micOn && accessOn ? .light : .off,
                       width: 120, height: 46, action: onContinue)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .onReceive(poll) { _ in Task { await permissions.refresh() } }
    }

    private func row(_ number: Int, _ title: String, _ note: String, on: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            EvaLegend(String(format: "%02d", number), color: Instrument.faint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Instrument.sans(15, .semibold)).foregroundStyle(Instrument.ink)
                Text(note).font(Instrument.sans(12)).foregroundStyle(Instrument.mute).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            EvaKey(label: on ? "allowed" : "allow", led: on ? .listening : .off, latched: on, width: 92, height: 44, action: action)
                .disabled(on)
        }
        .padding(.vertical, 14)
    }
}

// MARK: - 03 Engine

struct EngineStep: View {
    var onContinue: () -> Void
    @ObservedObject private var gemini = GeminiTranscriber.shared
    @ObservedObject private var anthropic = AnthropicTranscriber.shared
    @EvaState private var choice: TranscriptionChoice = .geminiFast

    private var ready: Bool {
        switch choice {
        case .geminiFast, .geminiRecorded: gemini.hasCredential
        case .codex: CodexCredential.load() != nil
        case .claude: anthropic.hasToken
        case .onDevice: true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("how eva listens")
            bodyText("Pick an engine. Eva finds Codex and Claude sign-ins on this Mac by itself; Gemini needs a free key.")
                .padding(.top, 8)
            VStack(spacing: 1) {
                ForEach(TranscriptionChoice.allCases) { option in
                    EngineChoiceRow(option: option, selected: choice == option, compact: true) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { choice = option }
                        option.save()
                    }
                }
            }
            .padding(.top, 14)
            EngineSetup(choice: choice).padding(.horizontal, 10).padding(.top, 10)
            Spacer()
            HStack {
                if !ready { Button(action: onContinue) { EvaLegend("set up later") }.buttonStyle(.plain) }
                Spacer()
                EvaKey(label: "continue", kind: ready ? .primary : .plain, led: ready ? .light : .off,
                       width: 120, height: 46, action: onContinue)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { choice = TranscriptionChoice.load() }
    }
}

// MARK: - 04 Try it

struct ReadyStep: View {
    var onComplete: () -> Void
    @ObservedObject private var readout = DictationReadout.shared
    @ObservedObject private var hotKeyManager = HotKeyManager.shared
    @EvaState private var tried = ""
    @EvaState private var language: TranscriptionLanguage = .auto
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                BigKeycap(legend: "fn", pressed: readout.state == .listening, size: 150)
                    .frame(width: 160, height: 160)
                VStack(alignment: .leading, spacing: 8) {
                    heading("hold fn to talk")
                    bodyText("Say a sentence, then let go. It lands below.")
                }
            }
            EvaReadout(padding: EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14)) {
                HStack(spacing: 7) {
                    EvaLED(state: statusLED)
                    ReadoutText(statusText, muted: true, size: 11)
                    Spacer()
                    if readout.state == .listening { EvaMeter(level: Double(min(1, readout.level * 1.6))) }
                }
                TextField("", text: $tried, prompt: Text("\u{2014}").foregroundColor(Color(hex: 0x5C5A55)), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(Instrument.sans(16))
                    .foregroundStyle(Color(hex: 0xF4F1EA))
                    .lineLimit(1...3)
                    .focused($fieldFocused)
            }
            .padding(.top, 14)
            VStack(alignment: .leading, spacing: 8) {
                GroupHeading(number: 1, title: "language", note: "what you speak")
                EvaKeyGroup(options: TranscriptionLanguage.quick.map { ($0, $0.name) },
                            selection: Binding(get: { language }, set: { language = $0; $0.save() }), keyWidth: 78, height: 38)
            }
            .padding(.top, 18)
            VStack(alignment: .leading, spacing: 8) {
                GroupHeading(number: 2, title: "keys")
                HStack(spacing: 8) {
                    EvaSwitchKey(label: "hold fn", isOn: $hotKeyManager.usePushToTalk, width: 96)
                    EvaLegend(hotKeyManager.usePushToTalk ? "or turn off to use opt space as a toggle" : "opt space starts and stops",
                              color: Instrument.faint)
                }
            }
            .padding(.top, 14)
            Spacer()
            HStack {
                Spacer()
                EvaKey(label: "start using eva", kind: .primary, led: .light, width: 150, height: 46, action: onComplete)
            }
        }
        .onAppear {
            language = TranscriptionLanguage.load()
            fieldFocused = true
        }
    }

    private var statusLED: LEDState {
        switch readout.state {
        case .listening: .listening
        case .writing: .writing
        case .pasted, .copied: .ready
        default: tried.isEmpty ? .off : .ready
        }
    }

    private var statusText: String {
        switch readout.state {
        case .listening: "listening"
        case .writing: "writing"
        case .pasted(let seconds): String(format: "pasted \u{00B7} %.1f s", seconds)
        case .failed: "didn\u{2019}t go through"
        case .nothingHeard: "nothing heard"
        default: tried.isEmpty ? "waiting for fn" : "pasted"
        }
    }
}
