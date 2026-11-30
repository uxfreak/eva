//
//  FloatingOrb.swift
//  eva
//
//  A floating orb that appears near the focused text input
//

import SwiftUI
import AppKit
import Combine

// MARK: - Floating Orb Controller

final class FloatingOrbController: ObservableObject {
    static let shared = FloatingOrbController()

    private var window: NSPanel?
    private var hostingView: NSHostingView<FloatingOrbView>?
    private let orbSize: CGFloat = 64
    private var positionUpdateTimer: Timer?

    @Published var isVisible = false
    @Published var isRecording = false
    @Published var isTranscribing = false
    @Published var currentState: OrbState = .idle
    @Published var audioLevel: Float = 0.0

    enum OrbState {
        case idle
        case listening
        case transcribing
        case success
        case error
    }

    private init() {
        setupWindow()
    }

    private func setupWindow() {
        // Larger frame to allow glow/shadow to render without clipping
        let windowSize = orbSize + 40

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: windowSize, height: windowSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        // Transparent window setup
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = false

        // Create transparent container
        let containerView = NSView(frame: NSRect(x: 0, y: 0, width: windowSize, height: windowSize))
        containerView.wantsLayer = true
        containerView.layer?.backgroundColor = .clear

        let orbView = FloatingOrbView(controller: self)
        let hostingView = NSHostingView(rootView: orbView)
        hostingView.frame = NSRect(x: 0, y: 0, width: windowSize, height: windowSize)

        containerView.addSubview(hostingView)
        panel.contentView = containerView

        self.hostingView = hostingView
        self.window = panel
    }

    private var capturedAppPID: pid_t = 0
    private var capturedWindowBounds: CGRect = .zero

    /// Session ID to prevent stale hide() calls from hiding a new session's orb
    private var currentSessionID: UUID = UUID()

    func show(near element: AXUIElement? = nil, appPID: pid_t = 0, windowBounds: CGRect = .zero) -> UUID {
        guard let window = window else {
            logError("Orb: Cannot show - window is nil")
            return currentSessionID
        }

        // Start a new session - any pending hide() from previous session will be ignored
        currentSessionID = UUID()
        let sessionID = currentSessionID

        // Store the captured app PID and window bounds for positioning
        capturedAppPID = appPID
        capturedWindowBounds = windowBounds

        // Show immediately at a safe fallback, then refine asynchronously via
        // the helper. Accessibility calls must never block the main thread.
        let position = fallbackPosition()
        window.setFrameOrigin(position)

        window.orderFrontRegardless()
        isVisible = true
        logInfo("Orb: Shown at (\(Int(position.x)), \(Int(position.y))) for PID \(appPID) session \(sessionID.uuidString.prefix(8))")

        updatePositionFromAccessibility(sessionID: sessionID)
        startPositionUpdates(sessionID: sessionID)

        return sessionID
    }

    func hide(sessionID: UUID? = nil) {
        // If a sessionID is provided, only hide if it matches the current session
        // This prevents stale hide() calls from previous recordings from hiding a new recording's orb
        if let sessionID = sessionID, sessionID != currentSessionID {
            logDebug("Orb: Ignoring stale hide() for session \(sessionID.uuidString.prefix(8)), current is \(currentSessionID.uuidString.prefix(8))")
            return
        }

        window?.orderOut(nil)
        let wasVisible = isVisible
        isVisible = false
        stopPositionUpdates()
        if wasVisible {
            logInfo("Orb: Hidden")
        }
    }

    func setState(_ state: OrbState) {
        DispatchQueue.main.async {
            let previousState = self.currentState
            self.currentState = state
            self.isRecording = (state == .listening)
            self.isTranscribing = (state == .transcribing)
            if previousState != state {
                logInfo("Orb: State changed \(self.stateString(previousState)) -> \(self.stateString(state))")
            }
        }
    }

    private func stateString(_ state: OrbState) -> String {
        switch state {
        case .idle: return "idle"
        case .listening: return "listening"
        case .transcribing: return "transcribing"
        case .success: return "success"
        case .error: return "error"
        }
    }

    func flashSuccess() {
        logInfo("Orb: Showing success flash (will auto-hide in 1.5s)")
        let sessionID = currentSessionID
        setState(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.hide(sessionID: sessionID)
        }
    }

    func flashError() {
        logInfo("Orb: Showing error flash (will auto-hide in 2s)")
        let sessionID = currentSessionID
        setState(.error)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.hide(sessionID: sessionID)
        }
    }

    func setAudioLevel(_ level: Float) {
        DispatchQueue.main.async {
            self.audioLevel = level
        }
    }

    private func fallbackPosition() -> NSPoint {
        let mouseLocation = NSEvent.mouseLocation
        return NSPoint(x: mouseLocation.x + 20, y: mouseLocation.y - orbSize / 2)
    }

    private func updatePositionFromAccessibility(sessionID: UUID) {
        let appPID = capturedAppPID
        let windowBounds = capturedWindowBounds
        let helper = HelperConnection.shared
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080)

        // Use window bounds minY for clamping in fullscreen mode
        // In fullscreen, screenFrame.minY is 0 but the visible window starts higher (e.g., y=69)
        let effectiveMinY = windowBounds.minY > screenFrame.minY ? windowBounds.minY : screenFrame.minY

        func isValidPosition(_ pos: NSPoint) -> Bool {
            if pos.x == 0 && pos.y == 0 { return false }
            if pos.x < 5 || pos.x > screenFrame.maxX - 5 { return false }
            if pos.y < screenFrame.minY || pos.y > screenFrame.maxY + 50 { return false }
            return true
        }

        // Check if this is a Terminal app (needs different positioning offsets)
        let bundleID = appPID > 0 ? NSRunningApplication(processIdentifier: appPID)?.bundleIdentifier : nil
        let isTerminal = bundleID == "com.apple.Terminal" ||
                         bundleID == "com.googlecode.iterm2" ||
                         bundleID == "com.github.wez.wezterm" ||
                         bundleID == "io.alacritty" ||
                         bundleID == "co.zeit.hyper" ||
                         bundleID?.contains("terminal") == true

        func apply(_ position: NSPoint, source: String) {
            guard self.isVisible, self.currentSessionID == sessionID else { return }
            self.window?.setFrameOrigin(position)
            logDebug("Orb position: using \(source) at (\(Int(position.x)), \(Int(position.y)))")
        }

        helper.getCursorPosition(forPID: appPID) { [weak self] cursorPos in
            DispatchQueue.main.async {
                guard let self, self.isVisible, self.currentSessionID == sessionID else { return }
                if let cursorPos, isValidPosition(cursorPos) {
                    let xOffset: CGFloat = isTerminal ? 10 : 5
                    let yOffset: CGFloat = isTerminal ? -15 : -45
                    let x = cursorPos.x - self.orbSize / 2 + xOffset
                    let y = cursorPos.y - self.orbSize / 2 + yOffset
                    apply(NSPoint(
                        x: min(max(x, screenFrame.minX), screenFrame.maxX - self.orbSize),
                        y: max(min(y, screenFrame.maxY - self.orbSize), effectiveMinY)
                    ), source: "text cursor")
                    return
                }

                helper.getFocusedElementFrame(forPID: appPID) { frame in
                    DispatchQueue.main.async {
                        guard self.isVisible, self.currentSessionID == sessionID else { return }
                        if let frame,
                           (frame.minX > 10 || frame.minY > 10),
                           frame.width > 20,
                           frame.height > 10 {
                            let x = frame.maxX + 12
                            let y = frame.midY - self.orbSize / 2
                            apply(NSPoint(
                                x: min(max(x, screenFrame.minX + 10), screenFrame.maxX - self.orbSize - 10),
                                y: max(min(y, screenFrame.maxY - self.orbSize), effectiveMinY)
                            ), source: "focused element")
                            return
                        }

                        guard appPID != 0 else { return }
                        helper.getFocusedWindowFrame(forPID: appPID) { frame in
                            DispatchQueue.main.async {
                                guard self.isVisible, self.currentSessionID == sessionID,
                                      let frame, frame.width > 100, frame.height > 100 else { return }
                                let x = frame.midX + frame.width / 4
                                let y = frame.midY
                                apply(NSPoint(
                                    x: min(max(x, screenFrame.minX + 10), screenFrame.maxX - self.orbSize - 10),
                                    y: max(min(y, screenFrame.maxY - self.orbSize), effectiveMinY)
                                ), source: "focused window")
                            }
                        }
                    }
                }
            }
        }
    }

    private func getElementFrame(_ element: AXUIElement) -> CGRect? {
        var positionValue: CFTypeRef?
        var sizeValue: CFTypeRef?

        let positionResult = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue)
        let sizeResult = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue)

        guard positionResult == .success,
              sizeResult == .success,
              let positionValue = positionValue,
              let sizeValue = sizeValue else {
            return nil
        }

        var position = CGPoint.zero
        var size = CGSize.zero

        AXValueGetValue(positionValue as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)

        // Convert from screen coordinates (top-left origin) to Cocoa coordinates (bottom-left origin)
        if let screen = NSScreen.main {
            let screenHeight = screen.frame.height
            position.y = screenHeight - position.y - size.height
        }

        return CGRect(origin: position, size: size)
    }

    private func startPositionUpdates(sessionID: UUID) {
        // Update position periodically in case the element moves
        // Use the captured app PID and window bounds to get position from helper
        positionUpdateTimer?.invalidate()
        positionUpdateTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self = self, self.isVisible, self.currentSessionID == sessionID else { return }
            self.updatePositionFromAccessibility(sessionID: sessionID)
        }
    }

    private func stopPositionUpdates() {
        positionUpdateTimer?.invalidate()
        positionUpdateTimer = nil
    }
}

// MARK: - Floating Orb View (Official Liquid Glass Only)

struct FloatingOrbView: View {
    @ObservedObject var controller: FloatingOrbController
    @ObservedObject private var readout = DictationReadout.shared

    /// Follow-cursor chip (spec §5.4): the readout's state in a small dark chip by the caret.
    var body: some View {
        HStack(spacing: 6) {
            EvaLED(state: readout.state.led, size: 7)
            Group {
                if readout.state == .listening {
                    TimelineView(.periodic(from: .now, by: 0.25)) { context in
                        Text(elapsed(at: context.date)).monospacedDigit()
                    }
                } else {
                    Text(chipWord)
                }
            }
            .font(Instrument.mono(11, .semibold))
            .foregroundStyle(Color(hex: 0xF2EFE8))
            .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Capsule().fill(Color(hex: 0x111113).opacity(0.92)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.22), radius: 6, y: 3)
        .scaleEffect(readout.state == .idle ? 0.85 : 1)
        .opacity(readout.state == .idle ? 0 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: readout.state)
        .frame(width: 104, height: 104)
        .environment(\.colorScheme, .dark)
    }

    private var chipWord: String {
        switch readout.state {
        case .writing: "writing"
        case .pasted: "pasted"
        case .nothingHeard: "nothing"
        case .failed: "retry"
        case .copied: "copied"
        case .cancelled: "cancelled"
        default: ""
        }
    }

    private func elapsed(at date: Date) -> String {
        let seconds = Int(date.timeIntervalSince(readout.startedAt ?? date))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
