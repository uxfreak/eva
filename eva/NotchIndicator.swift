//
//  NotchIndicator.swift
//  eva
//
//  PURPOSE: The notch readout (spec §5.4). A black instrument readout that hangs out of the
//           hardware notch (or the top edge on displays without one) and morphs between states.
//  INPUTS: DictationReadout.shared (state, level, live text). The coordinator's show/hide calls
//          only mark sessions; visibility follows the readout, so terminal states (pasted, failed,
//          copied…) stay up for their hold time and retry/paste-last outside a session also show.
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class NotchController: ObservableObject {
    static let shared = NotchController()

    /// Geometry of the screen the readout is on.
    @Published private(set) var notchWidth: CGFloat = 0
    @Published private(set) var notchHeight: CGFloat = 0
    @Published private(set) var isShown = false

    private var window: NSPanel?
    private var currentSessionID = UUID()
    private var cancellables = Set<AnyCancellable>()
    private var hideWork: DispatchWorkItem?
    private let panelWidth: CGFloat = 480
    private let panelExtra: CGFloat = 80

    private init() {
        DictationReadout.shared.$state
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.readoutChanged(state) }
            .store(in: &cancellables)
    }

    private var useFollowCursor: Bool { UserDefaults.standard.bool(forKey: "useFloatingOrb") }

    // MARK: - Coordinator interface (sessions)

    func show() -> UUID {
        currentSessionID = UUID()
        present()
        return currentSessionID
    }

    func hide(sessionID: UUID? = nil) {
        if let sessionID, sessionID != currentSessionID { return }
        // Terminal states fold away by themselves when the readout returns to idle.
        if DictationReadout.shared.state == .idle || DictationReadout.shared.state == .listening {
            dismiss()
        }
    }

    func setState(_ state: FloatingOrbController.OrbState) {}
    func setAudioLevel(_ level: Float) {}
    func flashError() {}

    // MARK: - Visibility

    private func readoutChanged(_ state: DictationReadout.State) {
        window?.ignoresMouseEvents = state != .failed
        if state == .idle {
            dismiss()
        } else if !isShown, !useFollowCursor || state.isTerminal {
            present()
        }
    }

    private func present() {
        hideWork?.cancel()
        let panel = window ?? makeWindow()
        guard let screen = targetScreen() else { return }
        measureNotch(on: screen)
        let height = notchHeight + panelExtra
        let frame = NSRect(x: screen.frame.midX - panelWidth / 2, y: screen.frame.maxY - height, width: panelWidth, height: height)
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        isShown = true
    }

    private func dismiss() {
        guard isShown else { return }
        isShown = false
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isShown else { return }
            self.window?.orderOut(nil)
        }
        hideWork = work
        // Let the readout fold back into the notch before the window goes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: work)
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: panelWidth, height: 120),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.worksWhenModal = true
        let host = NSHostingView(rootView: NotchReadoutView(controller: self, readout: .shared))
        host.frame = panel.contentLayoutRect
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        window = panel
        return panel
    }

    private func measureNotch(on screen: NSScreen) {
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchWidth = screen.frame.width - left.width - right.width
            notchHeight = screen.safeAreaInsets.top
        } else {
            notchWidth = 0
            notchHeight = 0
        }
    }

    private func targetScreen() -> NSScreen? {
        if let app = NSWorkspace.shared.frontmostApplication, let screen = screenForApp(app) { return screen }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func screenForApp(_ app: NSRunningApplication) -> NSScreen? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }
        for info in windows {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid == app.processIdentifier,
                  (info[kCGWindowLayer as String] as? Int ?? 0) == 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { continue }
            let point = NSPoint(x: bounds.midX, y: primaryHeight - bounds.midY)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) { return screen }
        }
        return nil
    }

    /// For `--render-ui`: draw as shown on a notch of this size, without a window.
    func previewForGallery(notchWidth: CGFloat, notchHeight: CGFloat) {
        self.notchWidth = notchWidth
        self.notchHeight = notchHeight
        isShown = true
    }

    // Kept for callers that positioned the old indicator relative to the status item.
    func updatePosition(relativeTo statusItemButton: NSStatusBarButton?) {}
}

// MARK: - View

struct NotchReadoutView: View {
    @ObservedObject var controller: NotchController
    @ObservedObject var readout: DictationReadout
    /// The last state worth showing. While the readout folds away after `pasted`, it keeps showing
    /// `pasted` instead of switching to the idle text mid-collapse.
    @EvaState private var lastShown: DictationReadout.State = .idle

    private var state: DictationReadout.State { readout.state == .idle ? lastShown : readout.state }
    private var showsLive: Bool { state == .listening && !readout.liveText.isEmpty }

    private var bodyWidth: CGFloat {
        // Folded: exactly the hardware notch, so nothing is left sticking out of it.
        guard controller.isShown else { return max(controller.notchWidth - 20, 0) }
        let base: CGFloat = switch state {
        case .listening: showsLive ? 420 : 250
        case .writing: 210
        case .pasted: 220
        case .nothingHeard: 230
        case .failed: 290
        case .copied: 270
        case .cancelled: 220
        case .idle: 200
        }
        return max(base, controller.notchWidth + 40)
    }

    private var contentHeight: CGFloat {
        guard controller.isShown else { return 0 }
        return showsLive ? 58 : 36
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                NotchTabShape(ear: controller.isShown ? 10 : 0, radius: controller.isShown ? 18 : 8)
                    .fill(Color.black)
                VStack(alignment: .leading, spacing: 5) {
                    line
                    if showsLive {
                        LiveTranscriptLine(text: readout.liveText)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .padding(.top, controller.notchHeight + 9)
                .padding(.horizontal, 24)
                .opacity(controller.isShown ? 1 : 0)
            }
            .frame(width: bodyWidth + 20, height: controller.notchHeight + contentHeight)
            // Folding away is one motion: tighten into the notch while fading out.
            .opacity(controller.isShown ? 1 : 0)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(controller.isShown ? .spring(response: 0.38, dampingFraction: 0.78) : .easeIn(duration: 0.22),
                   value: controller.isShown)
        .onChange(of: readout.state) { _, next in
            if next != .idle { lastShown = next }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.8), value: state)
        .animation(.spring(response: 0.34, dampingFraction: 0.8), value: showsLive)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private var line: some View {
        HStack(spacing: 8) {
            EvaLED(state: state.led, size: 7)
            Text(state.word)
                .font(Instrument.mono(12, .medium))
                .foregroundStyle(Color(hex: 0xF2EFE8))
                .contentTransition(.opacity)
                .lineLimit(1)
            Spacer(minLength: 8)
            switch state {
            case .listening:
                EvaMeter(level: Double(min(1, max(0, readout.level * 1.6))), segments: 8)
                TimelineView(.periodic(from: .now, by: 0.25)) { context in
                    ReadoutText(elapsed(at: context.date), muted: true, size: 11).monospacedDigit()
                }
            case .failed:
                Button {
                    RecordingCoordinator.shared.retry()
                } label: {
                    Text("retry").font(Instrument.mono(11, .semibold)).foregroundStyle(Instrument.amber)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Instrument.amber.opacity(0.5)))
                }
                .buttonStyle(.plain)
            default:
                if let detail = state.detail { ReadoutText(detail, muted: true, size: 11) }
            }
        }
    }

    private func elapsed(at date: Date) -> String {
        let seconds = Int(date.timeIntervalSince(readout.startedAt ?? date))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// A tab hanging from the top edge: concave ears into the menu bar, round bottom corners.
struct NotchTabShape: Shape {
    var ear: CGFloat
    var radius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, radius) }
        set { ear = newValue.first; radius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let r = min(radius, rect.height / 2, (rect.width - ear * 2) / 2)
        let e = min(ear, rect.height)
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + e, y: rect.minY + e), control: CGPoint(x: rect.minX + e, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + e, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + e + r, y: rect.maxY), control: CGPoint(x: rect.minX + e, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - e - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - e, y: rect.maxY - r), control: CGPoint(x: rect.maxX - e, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - e, y: rect.minY + e))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - e, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
