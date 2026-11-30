import Foundation

enum SiriRemoteButtonEvent: Equatable {
    case microphonePressed
    case microphoneReleased
    case backPressed
}

/// Pure timestamp-driven filter for the short release/press/release sequence
/// emitted by some A2854 remotes after a physical Siri-button release.
///
/// Invariants:
/// - A normal press/release pair is unchanged.
/// - A press inside `bounceInterval` after release and its matching release are
///   suppressed as one bounce pair.
/// - Back events and later intentional microphone presses are unchanged.
struct SiriRemoteButtonEventFilter {
    static let bounceInterval: TimeInterval = 0.15

    private var lastMicrophoneReleaseTimestamp: TimeInterval?
    private var suppressingBounceRelease = false

    mutating func ingest(
        _ events: [SiriRemoteButtonEvent],
        timestamp: TimeInterval
    ) -> [SiriRemoteButtonEvent] {
        events.compactMap { event in
            switch event {
            case .microphonePressed:
                if let lastRelease = lastMicrophoneReleaseTimestamp,
                   timestamp >= lastRelease,
                   timestamp - lastRelease <= Self.bounceInterval {
                    suppressingBounceRelease = true
                    return nil
                }
                suppressingBounceRelease = false
                return event

            case .microphoneReleased:
                if suppressingBounceRelease {
                    suppressingBounceRelease = false
                    return nil
                }
                lastMicrophoneReleaseTimestamp = timestamp
                return event

            case .backPressed:
                return event
            }
        }
    }
}

/// Pure decoder for the A2854 system-button report observed after macOS pairing.
///
/// Invariants:
/// - Unrelated reports never change state.
/// - Duplicate press/release reports never emit duplicate events.
/// - Only report 0xFB controls microphone push-to-talk and Back cancellation.
struct SiriRemoteMicrophoneDecoder {
    static let systemButtonReportID = 0xFB
    static let microphoneMask: UInt8 = 0x20
    // A2854's descriptor maps Generic Desktop System App Menu (the physical
    // Back/‹ button) to bit 6 of the same 13-bit system-button report.
    static let backMask: UInt8 = 0x40

    private(set) var isPressed = false
    private(set) var isBackPressed = false

    mutating func ingest(reportID: Int, bytes: [UInt8]) -> [SiriRemoteButtonEvent] {
        guard reportID == Self.systemButtonReportID, bytes.count >= 2 else {
            return []
        }

        var events: [SiriRemoteButtonEvent] = []
        let nextBackPressed = bytes[1] & Self.backMask != 0
        if nextBackPressed != isBackPressed {
            isBackPressed = nextBackPressed
            if nextBackPressed {
                events.append(.backPressed)
            }
        }

        let nextPressed = bytes[1] & Self.microphoneMask != 0
        if nextPressed != isPressed {
            isPressed = nextPressed
            events.append(nextPressed ? .microphonePressed : .microphoneReleased)
        }

        return events
    }
}
