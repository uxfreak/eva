//
//  EvaControls.swift
//  eva
//
//  PURPOSE: The instrument's parts (spec §3): key, key group, LED, readout, legend, grille,
//           faceplate, meter. Every Eva surface is built from these.
//  INVARIANTS: Keys are real Buttons (keyboard and VoiceOver work); LED state is also spoken.
//

import KeyboardShortcuts
import SwiftUI

// MARK: - LED

struct EvaLED: View {
    var state: LEDState
    var size: CGFloat = 6

    var body: some View {
        Circle()
            .fill(state.color)
            .overlay(Circle().strokeBorder(Color.black.opacity(state == .off ? 0.15 : 0), lineWidth: 0.5))
            .frame(width: size, height: size)
            .shadow(color: state.glows ? state.color.opacity(0.8) : .clear, radius: size * 0.8)
            .animation(.easeOut(duration: 0.14), value: state)
            .accessibilityHidden(true)
    }
}

// MARK: - Legend

struct EvaLegend: View {
    var text: String
    var color: Color = Instrument.mute
    var size: CGFloat = 10.5

    init(_ text: String, color: Color = Instrument.mute, size: CGFloat = 10.5) {
        self.text = text
        self.color = color
        self.size = size
    }

    var body: some View {
        Text(text.lowercased())
            .font(Instrument.mono(size, .medium))
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

// MARK: - Key

enum EvaKeyKind { case plain, primary }

struct EvaKeyStyle: ButtonStyle {
    var kind: EvaKeyKind = .plain
    var latched = false
    var led: LEDState?
    var minWidth: CGFloat = 56
    var height: CGFloat = 36

    func makeBody(configuration: Configuration) -> some View {
        let down = configuration.isPressed || latched
        let depth: CGFloat = down ? 3 : 5
        let drop: CGFloat = down ? 2 : 0
        let face: [Color] = switch kind {
        case .plain: down ? [Color(hex: 0xE4E1DA), Color(hex: 0xECE9E3)] : [.white, Color(hex: 0xEFEDE8)]
        case .primary: [Color(hex: 0xFF8D58), Color(hex: 0xFF6229)]
        }
        let skirt: [Color] = switch kind {
        case .plain: [Color(hex: 0xD8D5CE), Color(hex: 0xB7B2A9)]
        case .primary: [Color(hex: 0xEE561D), Color(hex: 0xB2390B)]
        }
        let labelColor: Color = kind == .primary ? Color(hex: 0xFFF6EF) : Instrument.ink

        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: skirt, startPoint: .top, endPoint: .bottom))
                .padding(.top, drop)
                .shadow(color: .black.opacity(down ? 0.2 : 0.19), radius: down ? 0.5 : 1, y: down ? 1 : 2)
                .shadow(color: .black.opacity(down ? 0 : 0.12), radius: 5, y: 6)
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(LinearGradient(colors: face, startPoint: .top, endPoint: .bottom))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.4), lineWidth: 0.75)
                )
                .padding(EdgeInsets(top: 2 + drop, leading: 2, bottom: depth, trailing: 2))
            // The legend is printed top-left; the LED sits in the corner over the face, as in the design.
            configuration.label
                .font(Instrument.mono(10.5, down ? .semibold : .medium))
                .foregroundStyle(labelColor)
                .textCase(.lowercase)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.top, 7 + drop)
                .padding(.leading, 9)
                .padding(.trailing, led == nil ? 9 : 14)
            if let led {
                EvaLED(state: kind == .primary && led != .off ? .light : led, size: 5)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 9 + drop)
                    .padding(.trailing, 7)
            }
        }
        .frame(minWidth: minWidth, minHeight: height, maxHeight: height, alignment: .topLeading)
        .contentShape(Rectangle())
        .animation(down ? .easeOut(duration: 0.11) : .spring(response: 0.22, dampingFraction: 0.6), value: down)
    }
}

/// A key that runs an action.
struct EvaKey: View {
    var label: String
    var kind: EvaKeyKind = .plain
    var led: LEDState?
    var latched = false
    var width: CGFloat?
    var height: CGFloat = 36
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
        }
        .buttonStyle(EvaKeyStyle(kind: kind, latched: latched, led: led, minWidth: width ?? 56, height: height))
        .frame(width: width)
        .accessibilityLabel(label)
    }
}

/// An on/off setting: the key latches down and its LED lights while on.
struct EvaSwitchKey: View {
    var label: String
    @Binding var isOn: Bool
    var width: CGFloat? = 56

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            Text(label)
        }
        .buttonStyle(EvaKeyStyle(latched: isOn, led: isOn ? .listening : .off, minWidth: width ?? 56))
        .frame(width: width)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "on" : "off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// A choice: a row of keys; the chosen one sits pressed with its LED lit.
struct EvaKeyGroup<Value: Hashable>: View {
    var options: [(Value, String)]
    @Binding var selection: Value
    var keyWidth: CGFloat = 72
    var height: CGFloat = 34

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.0) { value, label in
                Button {
                    selection = value
                } label: {
                    Text(label)
                }
                .buttonStyle(EvaKeyStyle(latched: selection == value, led: selection == value ? .listening : .off,
                                         minWidth: keyWidth, height: height))
                .frame(width: keyWidth)
                .accessibilityLabel(label)
                .accessibilityAddTraits(selection == value ? .isSelected : [])
            }
        }
    }
}

// MARK: - Readout

struct EvaReadout<Content: View>: View {
    var padding = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12)
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Instrument.readout)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.black.opacity(0.6), lineWidth: 1))
                .shadow(color: .white.opacity(0.67), radius: 0, y: 1)
        )
    }
}

struct ReadoutText: View {
    var text: String
    var muted = false
    var size: CGFloat = 12

    init(_ text: String, muted: Bool = false, size: CGFloat = 12) {
        self.text = text
        self.muted = muted
        self.size = size
    }

    var body: some View {
        Text(text)
            .font(Instrument.mono(size, .regular))
            .foregroundStyle(muted ? Instrument.readoutMute : Instrument.readoutText)
            .lineLimit(1)
    }
}

// MARK: - Grille, meter, faceplate

struct EvaGrille: View {
    var body: some View {
        Canvas { context, size in
            let pitch: CGFloat = 7
            let dot: CGFloat = 2.6
            var y = pitch / 2
            while y < size.height {
                var x = pitch / 2
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(x: x - dot / 2, y: y - dot / 2, width: dot, height: dot)),
                                 with: .color(.black.opacity(0.19)))
                    x += pitch
                }
                y += pitch
            }
        }
        .accessibilityHidden(true)
    }
}

struct EvaMeter: View {
    var level: Double  // 0...1
    var segments = 8

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(Double(index) < level * Double(segments) ? Instrument.signal : Color(hex: 0x3A3A3D))
                    .frame(width: 3, height: 10)
            }
        }
        .animation(.linear(duration: 0.08), value: level)
        .accessibilityHidden(true)
    }
}

struct Faceplate: ViewModifier {
    var radius: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Instrument.alu)
            )
    }
}

extension View {
    func faceplate(radius: CGFloat = 16) -> some View { modifier(Faceplate(radius: radius)) }
}

/// A numbered group heading: `01 recent ........ note`.
struct GroupHeading: View {
    var number: Int?
    var title: String
    var note: String?

    var body: some View {
        HStack(spacing: 8) {
            if let number { EvaLegend(String(format: "%02d", number), color: Instrument.faint) }
            EvaLegend(title, color: Instrument.ink)
            Spacer(minLength: 8)
            if let note { EvaLegend(note, color: Instrument.faint) }
        }
    }
}

/// The wordmark: `eva` with the signal point.
struct EvaWordmark: View {
    var size: CGFloat = 18

    var body: some View {
        HStack(alignment: .top, spacing: 1) {
            Text("eva")
                .font(Instrument.sans(size, .semibold))
                .tracking(-size * 0.03)
                .foregroundStyle(Instrument.ink)
            Circle().fill(Instrument.signal).frame(width: size * 0.28, height: size * 0.28).padding(.top, size * 0.12)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("eva")
    }
}

/// A shortcut spelled out for a legend: `ctrl opt v` (Geist Mono has no modifier glyphs).
func shortcutLegend(_ name: KeyboardShortcuts.Name) -> String? {
    guard let shortcut = KeyboardShortcuts.getShortcut(for: name) else { return nil }
    var parts: [String] = []
    if shortcut.modifiers.contains(.control) { parts.append("ctrl") }
    if shortcut.modifiers.contains(.option) { parts.append("opt") }
    if shortcut.modifiers.contains(.shift) { parts.append("shift") }
    if shortcut.modifiers.contains(.command) { parts.append("cmd") }
    let key = "\(shortcut)".filter { !"\u{2303}\u{2325}\u{21E7}\u{2318}".contains($0) }.lowercased()
    parts.append(key == " " ? "space" : key)
    return parts.joined(separator: " ")
}
