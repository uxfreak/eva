//
//  LiveTranscriptLine.swift
//  eva
//
//  PURPOSE: The live words in the notch readout. Each word comes into focus as it arrives (blur,
//           rise, fade), the newest words are bright and older ones dim, a signal caret follows the
//           last word, and the line scrolls left with the oldest words fading into the black.
//  INVARIANTS: Display only; never the transcript that is pasted. A revised word animates again.
//

import SwiftUI

struct LiveTranscriptLine: View {
    var text: String
    /// How many trailing words stay bright.
    var brightCount = 2

    /// The last 18 words, each keyed by its position in the whole sentence plus its text, so a word
    /// keeps its identity as older words scroll away and only new or revised words animate.
    private struct Word: Identifiable, Equatable {
        let position: Int
        let text: String
        var id: String { "\(position)-\(text)" }
    }

    private var words: [Word] {
        let all = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let start = max(0, all.count - 18)
        return all.enumerated().dropFirst(start).map { Word(position: $0.offset, text: $0.element) }
    }

    @EvaState private var contentWidth: CGFloat = 0

    var body: some View {
        // One layout, never rebuilt: left-aligned while the sentence fits; once it is wider than
        // the readout, the same line slides left by exactly the overflow (a ticker anchored at
        // the newest word) and the left-edge fade eases in. Swapping between two layouts made
        // the line hop a pixel at the moment it first overflowed.
        GeometryReader { proxy in
            let overflow = max(0, contentWidth - proxy.size.width)
            line
                .background(GeometryReader { measured in
                    Color.clear.preference(key: LineWidthKey.self, value: measured.size.width)
                })
                .offset(x: -overflow)
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                .mask(
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                            .frame(width: overflow > 0 ? 44 : 0)
                        Rectangle()
                    }
                )
                .animation(.spring(response: 0.32, dampingFraction: 0.9), value: overflow)
        }
        .frame(height: 18)
        .clipped()
        .onPreferenceChange(LineWidthKey.self) { contentWidth = $0 }
        .accessibilityLabel(text)
    }

    private var line: some View {
        HStack(spacing: 4) {
            let newest = (words.last?.position ?? 0)
            ForEach(words) { word in
                let age = newest - word.position
                Text(word.text)
                    .font(Instrument.sans(13, age < brightCount ? .medium : .regular))
                    .foregroundStyle(age < brightCount ? Color(hex: 0xF4F1EA) : Color(hex: 0x8F8A80))
                    .animation(.easeOut(duration: 0.35), value: age < brightCount)
                    .transition(.wordFocus)
            }
            LiveCaret()
        }
        .fixedSize()
    }
}

private struct LineWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// A thin signal caret that breathes like the LED.
private struct LiveCaret: View {
    @EvaState private var lit = true

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Instrument.signal)
            .frame(width: 2, height: 13)
            .shadow(color: Instrument.signal.opacity(0.8), radius: 3)
            .opacity(lit ? 1 : 0.25)
            .padding(.leading, 1)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { lit = false }
            }
    }
}

private struct WordFocus: ViewModifier {
    var progress: Double  // 0 = arriving, 1 = settled

    func body(content: Content) -> some View {
        content
            .blur(radius: (1 - progress) * 6)
            .opacity(progress)
            .offset(y: (1 - progress) * 5)
            .scaleEffect(0.96 + 0.04 * progress, anchor: .bottomLeading)
    }
}

extension AnyTransition {
    /// A word comes into focus: from blurred, low and faint to sharp.
    static var wordFocus: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: WordFocus(progress: 0), identity: WordFocus(progress: 1))
                .animation(.easeOut(duration: 0.28)),
            removal: .opacity.animation(.easeIn(duration: 0.12))
        )
    }
}
