//
//  DictationReadout.swift
//  eva
//
//  PURPOSE: The one observable state every indicator draws from (spec §5.4): the notch readout,
//           the follow-cursor chip and the menu-bar glyph.
//  INVARIANTS: Only RecordingCoordinator writes it. Terminal states (pasted, nothing heard, failed,
//              copied, cancelled) are shown briefly and then return to idle.
//

import Combine
import Foundation

@MainActor
final class DictationReadout: ObservableObject {
    static let shared = DictationReadout()

    enum State: Equatable {
        case idle
        case listening
        case writing
        case pasted(seconds: Double)
        case nothingHeard
        case failed
        case copied
        case cancelled

        var led: LEDState {
            switch self {
            case .idle: .off
            case .listening: .listening
            case .writing, .failed, .copied: .writing
            case .pasted: .ready
            case .nothingHeard, .cancelled: .dim
            }
        }

        var word: String {
            switch self {
            case .idle: "ready"
            case .listening: "rec"
            case .writing: "writing"
            case .pasted: "pasted"
            case .nothingHeard: "nothing heard"
            case .failed: "didn\u{2019}t go through"
            case .copied: "copied"
            case .cancelled: "cancelled"
            }
        }

        var detail: String? {
            switch self {
            case .pasted(let seconds): String(format: "%.1f s", seconds)
            case .failed: "retry"
            case .copied: "no text field"
            case .cancelled: "esc"
            default: nil
            }
        }

        var isTerminal: Bool {
            switch self {
            case .pasted, .nothingHeard, .failed, .copied, .cancelled: true
            default: false
            }
        }

        /// How long a terminal state stays on screen.
        var holdSeconds: Double {
            switch self {
            case .pasted: 1.2
            case .failed: 4.0
            case .copied: 2.5
            default: 1.6
            }
        }
    }

    @Published private(set) var state: State = .idle
    @Published var level: Float = 0
    @Published private(set) var startedAt: Date?
    @Published private(set) var releasedAt: Date?
    /// Interim words while listening (Gemini fast only); never used as the result.
    @Published var liveText = ""

    private var settleTask: Task<Void, Never>?

    func set(_ next: State) {
        settleTask?.cancel()
        switch next {
        case .listening:
            startedAt = Date()
            releasedAt = nil
            liveText = ""
        case .writing:
            releasedAt = Date()
        case .idle:
            liveText = ""
        default:
            break
        }
        state = next
        if next.isTerminal {
            let hold = next.holdSeconds
            settleTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(hold))
                guard !Task.isCancelled, let self, self.state == next else { return }
                self.state = .idle
            }
        }
    }

    /// Seconds from release to text, for the `pasted · 1.1 s` readout.
    var secondsSinceRelease: Double {
        guard let releasedAt else { return 0 }
        return Date().timeIntervalSince(releasedAt)
    }
}
