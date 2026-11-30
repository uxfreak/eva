//
//  UIGallery.swift
//  eva
//
//  PURPOSE: `eva --render-ui DIR` renders every instrument surface to PNG at 2x with the real
//           fonts and data, then quits. Used to compare the build against the Facet design.
//

import AppKit
import SwiftUI

@MainActor
enum UIGallery {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--render-ui"), index + 1 < args.count else { return false }
        let dir = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        render(to: dir)
        return true
    }

    private static func render(to dir: URL) {
        let noop: () -> Void = {}
        if CommandLine.arguments.contains("--demo") { HistoryStore.shared.showDemoEntries() }
        save(ContentView().frame(width: 344), "panel", dir)
        save(InstrumentWindowChrome(legend: "eva \u{00B7} settings") { SettingsView(scrolls: false) }
                .frame(width: 660).fixedSize(horizontal: false, vertical: true)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)), "settings", dir)
        save(window(640, 720, "eva \u{00B7} history") { HistoryView() }, "history", dir)
        save(window(520, 640, "eva \u{00B7} setup") { onboarding(WelcomeStep(onContinue: noop)) }, "onboarding-1", dir)
        save(window(520, 640, "eva \u{00B7} setup") { onboarding(PermissionsStep(permissions: .shared, onContinue: noop)) }, "onboarding-2", dir)
        save(window(520, 640, "eva \u{00B7} setup") { onboarding(EngineStep(onContinue: noop)) }, "onboarding-3", dir)
        save(window(520, 640, "eva \u{00B7} setup") { onboarding(ReadyStep(onComplete: noop)) }, "onboarding-4", dir)

        let states: [(String, DictationReadout.State)] = [
            ("listening", .listening), ("writing", .writing), ("pasted", .pasted(seconds: 1.1)), ("nothing", .nothingHeard),
            ("failed", .failed), ("copied", .copied), ("cancelled", .cancelled),
        ]
        NotchController.shared.previewForGallery(notchWidth: 185, notchHeight: 32)
        for (name, state) in states {
            DictationReadout.shared.set(state)
            DictationReadout.shared.level = 0.5
            save(NotchReadoutView(controller: .shared, readout: .shared).frame(width: 480, height: 112).background(Color(hex: 0xC9C1B4)),
                 "notch-\(name)", dir)
        }
        DictationReadout.shared.set(.listening)
        DictationReadout.shared.liveText = "so the review moves to thursday afternoon"
        save(NotchReadoutView(controller: .shared, readout: .shared).frame(width: 480, height: 112).background(Color(hex: 0xC9C1B4)),
             "notch-live", dir)
        DictationReadout.shared.liveText = "so the review moves to thursday afternoon because the morning is already packed with the design crit and two interviews"
        save(NotchReadoutView(controller: .shared, readout: .shared).frame(width: 480, height: 112).background(Color(hex: 0xC9C1B4)),
             "notch-live-long", dir)
        DictationReadout.shared.set(.idle)
    }

    private static func onboarding<V: View>(_ step: V) -> some View {
        VStack(alignment: .leading, spacing: 0) { step }
            .padding(.horizontal, 36)
            .padding(.bottom, 30)
            .padding(.top, 48)
    }

    private static func window<V: View>(_ w: CGFloat, _ h: CGFloat, _ legend: String, @ViewBuilder _ content: () -> V) -> some View {
        InstrumentWindowChrome(legend: legend) { content() }
            .frame(width: w, height: h)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private static func save<V: View>(_ view: V, _ name: String, _ dir: URL) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .light))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) else {
            logWarning("UIGallery: could not render \(name)")
            return
        }
        try? png.write(to: dir.appendingPathComponent("\(name).png"))
    }
}
