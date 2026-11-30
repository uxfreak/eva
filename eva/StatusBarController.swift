import AppKit
import Combine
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
    private var readoutCancellable: AnyCancellable?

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
        observeReadout()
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

    /// The menu-bar glyph (spec §4): a key outline with its LED. Idle is a template image;
    /// listening and writing light the LED in colour, so those images are not templates.
    static func menuBarGlyph(led: LEDState) -> NSImage {
        let size: CGFloat = 18
        let ledColor: NSColor? = switch led {
        case .listening: NSColor(srgbRed: 1, green: 0.373, blue: 0.141, alpha: 1)
        case .writing, .attention: NSColor(srgbRed: 1, green: 0.71, blue: 0.278, alpha: 1)
        default: nil
        }
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            let outline = NSBezierPath(roundedRect: NSRect(x: 1.8, y: 2.8, width: size - 3.6, height: size - 5.1),
                                       xRadius: 4.5, yRadius: 4.5)
            outline.lineWidth = 1.6
            (ledColor == nil ? NSColor.black : NSColor.labelColor).setStroke()
            outline.stroke()
            let dot = NSBezierPath(ovalIn: NSRect(x: size - 8.2, y: 4.8, width: 3.6, height: 3.6))
            (ledColor ?? NSColor.black).setFill()
            dot.fill()
            return true
        }
        image.isTemplate = ledColor == nil
        image.accessibilityDescription = "Eva"
        return image
    }

    private func createMenuBarIcon() -> NSImage {
        StatusBarController.menuBarGlyph(led: .off)
    }

    private func observeReadout() {
        readoutCancellable = DictationReadout.shared.$state
            .map(\.led)
            .removeDuplicates()
            .sink { [weak self] led in
                let shown: LEDState = (led == .listening || led == .writing) ? led : .off
                self?.statusItem.button?.image = StatusBarController.menuBarGlyph(led: shown)
            }
    }
}
