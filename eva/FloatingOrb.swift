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

    @EvaState private var breatheScale: CGFloat = 1.0

    var body: some View {
        // Liquid Glass orb - icons inside glass container for vibrant treatment
        iconView
            .frame(width: 44, height: 44)
            .modifier(GlassCompatModifier())
            .scaleEffect(breatheScale)
            .frame(width: 64, height: 64)
            .onAppear {
                withAnimation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true)) {
                    breatheScale = 1.04
                }
            }
    }

    // Accent color - Royal Gold from Eva color palette
    private let accentColor = EvaColors.royalGold

    @ViewBuilder
    private var iconView: some View {
        switch controller.currentState {
        case .idle:
            Image(systemName: "mic.fill")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(accentColor)

        case .listening:
            // Live waveform visualization
            LiveWaveformView(audioLevel: controller.audioLevel, color: accentColor)

        case .transcribing:
            // Minimal loading - three pulsing dots
            MinimalLoader(color: accentColor)

        case .success:
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(EvaColors.granted)

        case .error:
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(EvaColors.error)
        }
    }
}

// MARK: - Live Waveform View

struct LiveWaveformView: View {
    let audioLevel: Float
    let color: Color

    private let barCount = 5
    private let barSpacing: CGFloat = 2
    private let barWidth: CGFloat = 2
    private let maxHeight: CGFloat = 18
    private let minHeight: CGFloat = 3

    var body: some View {
        HStack(spacing: barSpacing) {
            ForEach(0..<barCount, id: \.self) { index in
                WaveformBar(
                    height: barHeight(for: index),
                    maxHeight: maxHeight,
                    color: color
                )
            }
        }
    }

    private func barHeight(for index: Int) -> CGFloat {
        let level = CGFloat(audioLevel)

        // Create varied heights based on index and audio level
        // Middle bars are taller, edges are shorter
        let centerIndex = CGFloat(barCount - 1) / 2.0
        let distanceFromCenter = abs(CGFloat(index) - centerIndex) / centerIndex
        let baseMultiplier = 1.0 - (distanceFromCenter * 0.4)

        // Add some variation
        let variation = sin(Double(index) * 1.5 + Double(level) * 10) * 0.2 + 0.8

        let height = minHeight + (maxHeight - minHeight) * level * baseMultiplier * variation
        return max(minHeight, min(maxHeight, height))
    }
}

struct WaveformBar: View {
    let height: CGFloat
    let maxHeight: CGFloat
    let color: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(color)
            .frame(width: 2, height: height)
            .animation(.easeOut(duration: 0.08), value: height)
    }
}

// MARK: - Minimal Loader

struct MinimalLoader: View {
    let color: Color
    @EvaState private var phase: Int = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(color)
                    .frame(width: 5, height: 5)
                    .opacity(phase == index ? 1.0 : 0.3)
            }
        }
        .onAppear {
            Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
                withAnimation(.easeInOut(duration: 0.2)) {
                    phase = (phase + 1) % 3
                }
            }
        }
    }
}

// MARK: - Glass Effect Compatibility

struct GlassCompatModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content
                .glassEffect(.clear, in: .circle)  // Liquid glass effect
                .overlay {
                    GlassEdgeBorder()
                }
        } else {
            content
                .background(.ultraThinMaterial, in: Circle())
                .overlay {
                    GlassEdgeBorder()
                }
        }
    }
}

// MARK: - Glass Edge Border

struct GlassEdgeBorder: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Circle()
            .strokeBorder(
                AngularGradient(
                    gradient: Gradient(colors: gradientColors),
                    center: .center,
                    startAngle: .degrees(-90),
                    endAngle: .degrees(270)
                ),
                lineWidth: 1.0
            )
            .opacity(borderOpacity)
    }

    private var gradientColors: [Color] {
        if colorScheme == .dark {
            // Brighter gradient for dark mode - more visible
            return [
                Color.white.opacity(0.5),
                Color.white.opacity(0.15),
                Color.white.opacity(0.05),
                Color.white.opacity(0.15),
                Color.white.opacity(0.5)
            ]
        } else {
            // Subtle gradient for light mode
            return [
                Color.white.opacity(0.9),
                Color.white.opacity(0.3),
                Color.black.opacity(0.05),
                Color.white.opacity(0.3),
                Color.white.opacity(0.9)
            ]
        }
    }

    private var borderOpacity: Double {
        colorScheme == .dark ? 0.8 : 0.6
    }
}
