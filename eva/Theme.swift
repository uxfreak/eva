//
//  Theme.swift
//  eva
//
//  Centralized color palette and theming
//

import SwiftUI

// MARK: - Color Palette

enum EvaColors {
    // Primary Colors
    static let midnightViolet = Color(hex: 0x160c28)
    static let royalGold = Color(hex: 0xefcb68)
    static let honeydew = Color(hex: 0xe1efe6)
    static let ashGrey = Color(hex: 0xaeb7b3)
    static let inkBlack = Color(hex: 0x000411)

    // Semantic Colors
    static let accent = royalGold
    static let background = midnightViolet
    static let backgroundDeep = inkBlack
    static let textPrimary = honeydew
    static let textSecondary = ashGrey

    // Status Colors
    static let granted = royalGold
    static let pending = ashGrey
    static let error = Color(hex: 0xE57373)  // Soft red for errors

    // Gradients
    static let accentGradient = LinearGradient(
        colors: [royalGold, royalGold.opacity(0.85)],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let backgroundGradient = LinearGradient(
        colors: [midnightViolet, inkBlack],
        startPoint: .top,
        endPoint: .bottom
    )

    static let logoGradient = LinearGradient(
        colors: [royalGold, royalGold.opacity(0.9)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Color Extension

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}
