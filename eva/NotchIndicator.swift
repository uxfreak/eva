//
//  NotchIndicator.swift
//  eva
//
//  A notch-style recording indicator that appears below the menu bar icon
//

import SwiftUI
import AppKit
import Combine

// MARK: - Notch Controller

final class NotchController: ObservableObject {
    static let shared = NotchController()

    private var window: NSPanel?
    private var hostingView: NSHostingView<NotchView>?

    // Default notch dimensions (used when no physical notch)
    private let defaultContentWidth: CGFloat = 100
    private let notchContentHeight: CGFloat = 36  // Height of content area below the notch
    private let earWidth: CGFloat = 12  // Width of outer curved ears

    // Dynamic dimensions based on physical notch
    private var physicalNotchWidth: CGFloat?
    private var physicalNotchHeight: CGFloat = 0  // Safe area inset (menu bar + notch height)

    private var notchContentWidth: CGFloat {
        physicalNotchWidth ?? defaultContentWidth
    }
    private var hasPhysicalNotch: Bool {
        physicalNotchWidth != nil
    }
    private var totalWidth: CGFloat {
        hasPhysicalNotch ? notchContentWidth : notchContentWidth + (earWidth * 2)
    }
    private var totalHeight: CGFloat {
        // For physical notch: extend from top of screen (notch area + content below)
        // For no notch: just content area with ears
        hasPhysicalNotch ? physicalNotchHeight + notchContentHeight : notchContentHeight + earWidth
    }

    @Published var isVisible = false
    @Published var currentState: FloatingOrbController.OrbState = .idle
    @Published var audioLevel: Float = 0.0

    /// Session ID to prevent stale hide() calls
    private var currentSessionID: UUID = UUID()

    /// Bumped by every show(); a hide's fade completion orders the panel out
    /// only if no show() happened after that hide started.
    private var visibilityGeneration = 0

    private init() {
        setupWindow()
    }

    private func setupWindow() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: totalWidth, height: totalHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true  // defer: true is more reliable for panels
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false  // No shadow - seamless with menu bar
        // Use .screenSaver level to appear above the menu bar/notch area
        panel.level = .screenSaver
        // Remove .stationary - it was causing intermittent fullscreen visibility issues
        // .canJoinAllSpaces + .fullScreenAuxiliary is the key combo for fullscreen overlay
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true

        // Ensure the panel can appear above fullscreen apps
        panel.worksWhenModal = true

        let notchView = NotchView(
            controller: self,
            contentWidth: notchContentWidth,
            contentHeight: notchContentHeight,
            notchAreaHeight: physicalNotchHeight,
            earWidth: earWidth,
            hasPhysicalNotch: hasPhysicalNotch
        )
        let hostingView = NSHostingView(rootView: notchView)
        hostingView.frame = NSRect(x: 0, y: 0, width: totalWidth, height: totalHeight)

        panel.contentView = hostingView

        self.hostingView = hostingView
        self.window = panel
    }

    func show() -> UUID {
        guard let window = window else {
            logError("Notch: Cannot show - window is nil")
            return currentSessionID
        }

        currentSessionID = UUID()
        let sessionID = currentSessionID
        visibilityGeneration += 1

        // One screen decides both the notch style and the position: the
        // frontmost app's screen, falling back to the main screen.
        guard let screen = targetScreen() else {
            logError("Notch: No screen available for positioning")
            return sessionID
        }

        // Detect physical notch on that screen and get its width
        detectPhysicalNotch(on: screen)

        // Recreate the view with updated dimensions
        updateNotchView()

        // Update window size
        window.setContentSize(NSSize(width: totalWidth, height: totalHeight))
        hostingView?.frame = NSRect(x: 0, y: 0, width: totalWidth, height: totalHeight)

        // Position at top of the same screen
        position(on: screen)

        // Re-apply window level and collection behavior before showing
        // This helps with fullscreen spaces where the window state can become stale
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        // Simple fade-in animation
        window.alphaValue = 0
        window.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
        }

        isVisible = true
        logInfo("Notch: Shown (physicalNotch=\(hasPhysicalNotch), width=\(notchContentWidth), height=\(totalHeight)), session \(sessionID.uuidString.prefix(8))")

        // Re-assert window order after a short delay to handle async fullscreen space transitions
        // macOS fullscreen transitions are asynchronous and can cause windows to be hidden
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self, self.isVisible, self.currentSessionID == sessionID else { return }
            window.orderFrontRegardless()
        }

        return sessionID
    }

    private func detectPhysicalNotch(on screen: NSScreen) {
        guard #available(macOS 12.0, *) else {
            physicalNotchWidth = nil
            physicalNotchHeight = 0
            return
        }

        // Check if screen has a notch (external displays never do: pill style)
        guard screen.safeAreaInsets.top > 0,
              let leftArea = screen.auxiliaryTopLeftArea,
              let rightArea = screen.auxiliaryTopRightArea else {
            physicalNotchWidth = nil
            physicalNotchHeight = 0
            return
        }

        // Calculate notch dimensions from the widths of the unobscured areas,
        // which does not depend on where this screen sits in global space
        physicalNotchWidth = screen.frame.width - leftArea.width - rightArea.width
        physicalNotchHeight = screen.safeAreaInsets.top
        logInfo("Notch: Detected physical notch - width: \(physicalNotchWidth ?? 0), height: \(physicalNotchHeight)")
    }

    private func updateNotchView() {
        let notchView = NotchView(
            controller: self,
            contentWidth: notchContentWidth,
            contentHeight: notchContentHeight,
            notchAreaHeight: physicalNotchHeight,
            earWidth: earWidth,
            hasPhysicalNotch: hasPhysicalNotch
        )
        let newHostingView = NSHostingView(rootView: notchView)
        newHostingView.frame = NSRect(x: 0, y: 0, width: totalWidth, height: totalHeight)

        window?.contentView = newHostingView
        self.hostingView = newHostingView
    }

    func hide(sessionID: UUID? = nil) {
        if let sessionID = sessionID, sessionID != currentSessionID {
            logDebug("Notch: Ignoring stale hide() for session \(sessionID.uuidString.prefix(8))")
            return
        }

        guard let window = window else { return }

        // Simple fade-out animation. A show() for a newer session inside the
        // fade bumps the generation, and this completion must not hide it.
        let generation = visibilityGeneration
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.visibilityGeneration == generation, !self.isVisible else {
                logDebug("Notch: Skipping orderOut - shown again during fade")
                return
            }
            window.orderOut(nil)
        })

        let wasVisible = isVisible
        isVisible = false
        if wasVisible {
            logInfo("Notch: Hidden")
        }
    }

    func setState(_ state: FloatingOrbController.OrbState) {
        DispatchQueue.main.async {
            let previousState = self.currentState
            self.currentState = state
            if previousState != state {
                logInfo("Notch: State changed \(previousState) -> \(state)")
            }
        }
    }

    func setAudioLevel(_ level: Float) {
        DispatchQueue.main.async {
            self.audioLevel = level
        }
    }

    func flashError() {
        logInfo("Notch: Showing error flash (will auto-hide in 2s)")
        let sessionID = currentSessionID
        setState(.error)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.hide(sessionID: sessionID)
        }
    }

    /// The screen the indicator belongs on: the frontmost app's, else the main screen
    private func targetScreen() -> NSScreen? {
        if let frontApp = NSWorkspace.shared.frontmostApplication,
           let appScreen = getScreenForApp(frontApp) {
            return appScreen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    /// Position the notch indicator at the top of the target screen
    /// Works in both normal and full-screen modes
    private func positionAtTop() {
        guard let screen = targetScreen() else {
            logError("Notch: No screen available for positioning")
            return
        }
        position(on: screen)
    }

    private func position(on screen: NSScreen) {
        guard let window = window else { return }

        let screenFrame = screen.frame

        // Calculate X position - center on screen, or align with notch if present
        let x: CGFloat
        if hasPhysicalNotch, #available(macOS 12.0, *),
           let leftArea = screen.auxiliaryTopLeftArea {
            // Align with physical notch (left unobscured area ends where it starts)
            x = screenFrame.minX + leftArea.width
        } else {
            // Center on screen
            x = screenFrame.midX - totalWidth / 2
        }

        // Y position - always at the very top of the screen
        let y = screenFrame.maxY - totalHeight

        window.setFrameOrigin(NSPoint(x: x, y: y))
        logDebug("Notch: Positioned at (\(x), \(y)) on screen \(screenFrame)")
    }

    /// Get the screen containing the frontmost application's frontmost window
    private func getScreenForApp(_ app: NSRunningApplication) -> NSScreen? {
        // Try to find the screen containing the app's windows
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windowList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }

        // CGWindow bounds are Quartz global coordinates (top-left origin of the
        // primary screen, y down); NSScreen frames are Cocoa (bottom-left of the
        // primary screen, y up). The primary screen is screens.first, not .main.
        guard let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }

        for windowInfo in windowList {
            guard let windowPID = windowInfo[kCGWindowOwnerPID as String] as? pid_t,
                  windowPID == app.processIdentifier,
                  (windowInfo[kCGWindowLayer as String] as? Int ?? 0) == 0,
                  let boundsDict = windowInfo[kCGWindowBounds as String] as? NSDictionary,
                  let quartzBounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            // Find which screen contains this window's centre
            let cocoaPoint = NSPoint(x: quartzBounds.midX, y: primaryHeight - quartzBounds.midY)
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(cocoaPoint) }) {
                return screen
            }
        }

        return nil
    }

    /// Legacy method - kept for compatibility
    private func positionBelowMenuBar() {
        positionAtTop()
    }

    /// Legacy method - kept for compatibility
    func updatePosition(relativeTo statusItemButton: NSStatusBarButton?) {
        positionAtTop()
    }
}

// MARK: - Notch View

struct NotchView: View {
    @ObservedObject var controller: NotchController
    let contentWidth: CGFloat
    let contentHeight: CGFloat
    let notchAreaHeight: CGFloat  // Height of the physical notch area (0 if no notch)
    let earWidth: CGFloat
    let hasPhysicalNotch: Bool

    private let bottomCornerRadius: CGFloat = 14

    var body: some View {
        if hasPhysicalNotch {
            // Full height rectangle from top of screen through notch area
            VStack(spacing: 0) {
                // Top part - fills the physical notch area (transparent, notch hardware shows through)
                Color.black
                    .frame(height: notchAreaHeight)

                // Bottom part - content area below the notch with rounded bottom corners
                ZStack {
                    UnevenRoundedRectangle(
                        topLeadingRadius: 0,
                        bottomLeadingRadius: bottomCornerRadius,
                        bottomTrailingRadius: bottomCornerRadius,
                        topTrailingRadius: 0
                    )
                    .fill(Color(NSColor.black))

                    // Content centered in the bottom area
                    contentView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: contentHeight)
            }
            .frame(width: contentWidth)
        } else {
            // Standalone notch with ears (for Macs without physical notch)
            ZStack(alignment: .top) {
                NotchWithEarsShape(
                    contentWidth: contentWidth,
                    contentHeight: contentHeight,
                    earRadius: earWidth,
                    bottomCornerRadius: bottomCornerRadius
                )
                .fill(Color(NSColor.black))

                // Content centered in the main notch area
                contentView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(width: contentWidth, height: contentHeight)
                    .offset(y: earWidth)  // Offset down past the ears
            }
            .frame(width: contentWidth + (earWidth * 2), height: contentHeight + earWidth)
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch controller.currentState {
        case .idle:
            Image(systemName: "mic.fill")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(EvaColors.royalGold)

        case .listening:
            LiveWaveformView(audioLevel: controller.audioLevel, color: EvaColors.royalGold)

        case .transcribing:
            MinimalLoader(color: EvaColors.royalGold)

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

// MARK: - Notch With Ears Shape
//
// Creates a shape like this:
//
//  ╭──┘              └──╮   <- Ears curve up and outward (these are transparent cutouts)
//  │                    │
//  │      CONTENT       │   <- Main notch body (solid)
//  │                    │
//  ╰────────────────────╯   <- Bottom rounded corners
//
// The "ears" are actually inverted curves that make it look like the notch
// is blending into the menu bar above it.

struct NotchWithEarsShape: Shape {
    let contentWidth: CGFloat
    let contentHeight: CGFloat
    let earRadius: CGFloat
    let bottomCornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()

        let totalWidth = contentWidth + (earRadius * 2)
        let totalHeight = contentHeight + earRadius

        // Center the shape in the rect
        let offsetX = (rect.width - totalWidth) / 2
        let offsetY = (rect.height - totalHeight) / 2

        // Key points
        let leftEarEnd = offsetX
        let leftMainStart = offsetX + earRadius
        let rightMainEnd = offsetX + earRadius + contentWidth
        let rightEarStart = offsetX + totalWidth

        let topY = offsetY
        let earBottomY = offsetY + earRadius
        let bottomY = offsetY + totalHeight

        // Start at the top-left corner (end of left ear)
        path.move(to: CGPoint(x: leftEarEnd, y: topY))

        // Go across the top (this sits behind/inside the menu bar)
        path.addLine(to: CGPoint(x: rightEarStart, y: topY))

        // Right ear - curve INWARD (concave) from top-right down to main body
        // Control point at INNER corner creates concave curve
        path.addQuadCurve(
            to: CGPoint(x: rightMainEnd, y: earBottomY),
            control: CGPoint(x: rightMainEnd, y: topY)
        )

        // Right side of main body going down
        path.addLine(to: CGPoint(x: rightMainEnd, y: bottomY - bottomCornerRadius))

        // Bottom-right corner
        path.addQuadCurve(
            to: CGPoint(x: rightMainEnd - bottomCornerRadius, y: bottomY),
            control: CGPoint(x: rightMainEnd, y: bottomY)
        )

        // Bottom edge
        path.addLine(to: CGPoint(x: leftMainStart + bottomCornerRadius, y: bottomY))

        // Bottom-left corner
        path.addQuadCurve(
            to: CGPoint(x: leftMainStart, y: bottomY - bottomCornerRadius),
            control: CGPoint(x: leftMainStart, y: bottomY)
        )

        // Left side of main body going up
        path.addLine(to: CGPoint(x: leftMainStart, y: earBottomY))

        // Left ear - curve INWARD (concave) from main body up to top-left
        // Control point at INNER corner creates concave curve
        path.addQuadCurve(
            to: CGPoint(x: leftEarEnd, y: topY),
            control: CGPoint(x: leftMainStart, y: topY)
        )

        path.closeSubpath()

        return path
    }
}
