//
//  InstrumentWindow.swift
//  eva
//
//  PURPOSE: One way to host an instrument surface in a window: aluminium all the way to the edges,
//           traffic lights over the content, a printed legend where the title would be.
//

import AppKit
import SwiftUI

@MainActor
final class InstrumentWindowHost<Content: View> {
    private var window: NSWindow?
    private let size: NSSize
    private let legend: String
    private let make: () -> Content

    init(size: NSSize, legend: String, make: @escaping () -> Content) {
        self.size = size
        self.legend = legend
        self.make = make
    }

    func show() {
        NotificationCenter.default.post(name: .evaClosePopover, object: nil)
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let root = InstrumentWindowChrome(legend: legend) { make() }
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hosting
        window.setContentSize(size)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.backgroundColor = NSColor(srgbRed: 0.937, green: 0.929, blue: 0.91, alpha: 1)
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        window.title = legend
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
    }
}

struct InstrumentWindowChrome<Content: View>: View {
    var legend: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                EvaLegend(legend, color: Instrument.faint)
            }
            .frame(height: 28)
            .padding(.horizontal, 16)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Instrument.alu.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .top)
        .environment(\.colorScheme, .light)
    }
}

@MainActor
enum SettingsWindowController {
    static let shared = InstrumentWindowHost(size: NSSize(width: 660, height: 880), legend: "eva \u{00B7} settings") {
        SettingsView()
    }
}

@MainActor
enum HistoryWindowController {
    static let shared = InstrumentWindowHost(size: NSSize(width: 640, height: 720), legend: "eva \u{00B7} history") {
        HistoryView()
    }
}
