//
//  EvaInstrument.swift
//  eva
//
//  PURPOSE: Tokens and fonts of the instrument identity (docs/identity-v2-spec.md §2).
//  INVARIANTS: Signal orange is light, never paint: only LEDs and the one primary key use it.
//

import AppKit
import CoreText
import SwiftUI

enum Instrument {
    // Light
    static let signal = Color(hex: 0xFF5F24)
    static let amber = Color(hex: 0xFFB547)
    static let green = Color(hex: 0x43D17A)
    static let ledOff = Color(hex: 0xB9B4AA)
    static let ledDim = Color(hex: 0x6B6B6F)
    // Ink
    static let ink = Color(hex: 0x1D1D1F)
    static let mute = Color(hex: 0x77736B)
    static let faint = Color(hex: 0xA39E95)
    static let rule = Color.black.opacity(0.10)
    static let ruleSoft = Color.black.opacity(0.06)
    // Surfaces
    static let alu = LinearGradient(colors: [Color(hex: 0xEFEDE8), Color(hex: 0xDDDAD3)], startPoint: .top, endPoint: .bottom)
    static let readout = LinearGradient(colors: [Color(hex: 0x1B1B1D), Color(hex: 0x111112)], startPoint: .top, endPoint: .bottom)
    static let readoutText = Color(hex: 0xEDEAE3)
    static let readoutMute = Color(hex: 0x8F8A80)
    static let attention = Color(hex: 0xF3E3C2)
    static let attentionLine = Color(hex: 0xE3C68C)
    static let attentionText = Color(hex: 0x5C3D00)
    static let failedText = Color(hex: 0x8A5A00)

    // Type
    static let sansFamily = "Geist"
    static let monoFamily = "Geist Mono"

    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.custom(sansFamily, size: size).weight(weight)
    }

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        Font.custom(monoFamily, size: size).weight(weight)
    }

    /// Registers the bundled Geist faces once, for this process only.
    static func registerFonts() {
        guard !fontsRegistered else { return }
        fontsRegistered = true
        let urls = (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [])
            + (Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [])
        for url in urls {
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                logWarning("Instrument: could not register \(url.lastPathComponent)")
            }
        }
    }

    private static var fontsRegistered = false
}

/// What the LED says. One colour per meaning, everywhere.
enum LEDState: Equatable {
    case off
    case listening
    case writing
    case ready
    case attention
    case dim
    /// Cream light on the primary key.
    case light

    var color: Color {
        switch self {
        case .off: Instrument.ledOff
        case .listening: Instrument.signal
        case .writing, .attention: Instrument.amber
        case .ready: Instrument.green
        case .dim: Instrument.ledDim
        case .light: Color(hex: 0xFFF4D6)
        }
    }

    var glows: Bool { self != .off && self != .dim }
}
