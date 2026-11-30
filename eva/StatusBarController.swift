import AppKit
import SwiftUI

/// Monitors outside clicks to dismiss the popover.
final class EventMonitor {
    private var monitor: Any?
    private let mask: NSEvent.EventTypeMask
    private let handler: (NSEvent?) -> Void

    init(mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent?) -> Void) {
        self.mask = mask
        self.handler = handler
    }

    func start() {
        monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler)
    }

    func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

/// Status bar controller hosting the SwiftUI content in a popover.
final class StatusBarController {
    static var shared: StatusBarController?

    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var eventMonitor: EventMonitor?

    /// Expose the status item button for positioning other UI elements
    var statusItemButton: NSStatusBarButton? {
        statusItem.button
    }

    init() {
        popover = NSPopover()
        popover.behavior = .transient

        let hostingController = NSHostingController(rootView: ContentView())
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = .clear
        // Let SwiftUI determine the size via .fixedSize()
        hostingController.sizingOptions = .intrinsicContentSize
        popover.contentViewController = hostingController

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = createMenuBarIcon()
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        // Set shared instance for other components to access (after all properties initialized)
        StatusBarController.shared = self

        NotificationCenter.default.addObserver(self, selector: #selector(closeFromNotification(_:)), name: .evaClosePopover, object: nil)

        let monitor = EventMonitor(mask: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return }
            if self.popover.isShown {
                self.closePopover(event)
            }
        }
        eventMonitor = monitor
        monitor.start()
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover(sender)
        } else {
            showPopover(sender)
        }
    }

    func showPopover(_ sender: Any?) {
        if let button = statusItem.button {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.becomeKey()
        }
    }

    func closePopover(_ sender: Any?) {
        popover.performClose(sender)
    }

    @objc private func closeFromNotification(_ notification: Notification) {
        closePopover(nil)
    }

    // MARK: - Icon Creation

    private func createMenuBarIcon() -> NSImage {
        let size: CGFloat = 22
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { rect in
            let swiftUIPath = EvaLogoShape().path(in: rect)
            let bezierPath = NSBezierPath(cgPath: swiftUIPath.cgPath)
            NSColor.labelColor.setFill()
            bezierPath.fill()
            return true
        }
        image.isTemplate = true // Adapts to light/dark mode
        return image
    }
}
