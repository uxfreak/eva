//
//  OnboardingWindowController.swift
//  eva
//
//  Shows onboarding window on first launch
//

import AppKit
import SwiftUI

final class OnboardingWindowController {
    private var window: NSWindow?

    static let shared = OnboardingWindowController()

    private init() {}

    var needsOnboarding: Bool {
        !UserDefaults.standard.bool(forKey: "onboardingComplete")
    }

    func showIfNeeded() {
        guard needsOnboarding else { return }
        show()
    }

    func show() {
        if window != nil {
            window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let onboardingView = OnboardingView(isOnboardingComplete: Binding(
            get: { !self.needsOnboarding },
            set: { completed in
                if completed {
                    self.close()
                }
            }
        ))

        let hostingController = NSHostingController(rootView: InstrumentWindowChrome(legend: "eva \u{00B7} setup") { onboardingView })
        hostingController.sizingOptions = []

        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        newWindow.contentViewController = hostingController
        newWindow.setContentSize(NSSize(width: 520, height: 640))
        newWindow.titlebarAppearsTransparent = true
        newWindow.titleVisibility = .hidden
        newWindow.isMovableByWindowBackground = true
        newWindow.appearance = NSAppearance(named: .aqua)
        newWindow.title = "Welcome to eva"
        newWindow.center()
        newWindow.isReleasedWhenClosed = false
        newWindow.level = .floating

        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
        window = nil
    }
}
