#!/usr/bin/env swift

import Cocoa

// Eva brand colors
let midnightViolet = NSColor(red: 22/255, green: 12/255, blue: 40/255, alpha: 1.0)  // #160c28
let royalGold = NSColor(red: 239/255, green: 203/255, blue: 104/255, alpha: 1.0)     // #efcb68

func createAppIcon(size: Int, outputPath: String) {
    let iconSize = CGFloat(size)

    let image = NSImage(size: NSSize(width: iconSize, height: iconSize))
    image.lockFocus()

    // Draw rounded rect background with Midnight Violet
    let bgPath = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: iconSize, height: iconSize),
                              xRadius: iconSize * 0.22,
                              yRadius: iconSize * 0.22)
    midnightViolet.setFill()
    bgPath.fill()

    // Draw logo (Royal Gold "e") - using EvaLogoShape path
    royalGold.setFill()

    let scale = iconSize / 1024.0

    // Helper to convert SVG coordinates to Cocoa (Y-flip)
    func p(_ x: Double, _ y: Double) -> NSPoint {
        return NSPoint(x: x * scale, y: (1024 - y) * scale)
    }

    let logoPath = NSBezierPath()

    // Outer "e" shape (with built-in ~128px padding in 1024x1024 viewBox)
    logoPath.move(to: p(128.62, 766.976))

    logoPath.curve(to: p(224.736, 731.648),
                   controlPoint1: p(154.458, 758.784),
                   controlPoint2: p(186.497, 747.008))

    logoPath.curve(to: p(333.255, 680.96),
                   controlPoint1: p(262.976, 715.264),
                   controlPoint2: p(299.149, 698.368))

    logoPath.curve(to: p(282.096, 453.632),
                   controlPoint1: p(299.149, 615.424),
                   controlPoint2: p(282.096, 539.648))

    logoPath.curve(to: p(317.752, 286.208),
                   controlPoint1: p(282.096, 390.144),
                   controlPoint2: p(293.981, 334.336))

    logoPath.curve(to: p(416.969, 171.008),
                   controlPoint1: p(341.523, 237.056),
                   controlPoint2: p(374.595, 198.656))

    logoPath.curve(to: p(561.143, 128),
                   controlPoint1: p(459.343, 142.336),
                   controlPoint2: p(507.401, 128))

    logoPath.curve(to: p(682.064, 160.256),
                   controlPoint1: p(606.618, 128),
                   controlPoint2: p(646.925, 138.752))

    logoPath.curve(to: p(764.228, 246.272),
                   controlPoint1: p(717.203, 180.736),
                   controlPoint2: p(744.591, 209.408))

    logoPath.curve(to: p(793.683, 373.76),
                   controlPoint1: p(783.864, 283.136),
                   controlPoint2: p(793.683, 325.632))

    logoPath.curve(to: p(530.138, 722.432),
                   controlPoint1: p(789.549, 496.64),
                   controlPoint2: p(701.7, 612.864))

    logoPath.curve(to: p(672.762, 765.44),
                   controlPoint1: p(564.244, 751.104),
                   controlPoint2: p(611.785, 765.44))

    logoPath.curve(to: p(762.677, 753.152),
                   controlPoint1: p(702.734, 765.44),
                   controlPoint2: p(732.706, 761.344))

    logoPath.curve(to: p(849.492, 719.36),
                   controlPoint1: p(792.649, 744.96),
                   controlPoint2: p(821.587, 733.696))

    logoPath.curve(to: p(883.598, 770.048),
                   controlPoint1: p(864.995, 730.624),
                   controlPoint2: p(876.363, 747.52))

    logoPath.curve(to: p(896, 833.024),
                   controlPoint1: p(891.866, 791.552),
                   controlPoint2: p(896, 812.544))

    logoPath.curve(to: p(787.482, 879.104),
                   controlPoint1: p(861.894, 852.48),
                   controlPoint2: p(825.721, 867.84))

    logoPath.curve(to: p(666.561, 896),
                   controlPoint1: p(749.242, 890.368),
                   controlPoint2: p(708.935, 896))

    logoPath.line(to: p(665.011, 896))

    logoPath.curve(to: p(514.635, 868.352),
                   controlPoint1: p(611.268, 896),
                   controlPoint2: p(561.143, 886.784))

    logoPath.curve(to: p(404.567, 788.48),
                   controlPoint1: p(469.161, 848.896),
                   controlPoint2: p(432.472, 822.272))

    logoPath.curve(to: p(282.096, 845.312),
                   controlPoint1: p(366.327, 807.936),
                   controlPoint2: p(325.503, 826.88))

    logoPath.curve(to: p(173.578, 885.248),
                   controlPoint1: p(239.722, 862.72),
                   controlPoint2: p(203.549, 876.032))

    logoPath.curve(to: p(137.922, 834.56),
                   controlPoint1: p(157.042, 870.912),
                   controlPoint2: p(145.156, 854.016))

    logoPath.curve(to: p(128.62, 766.976),
                   controlPoint1: p(129.654, 815.104),
                   controlPoint2: p(126.553, 792.576))

    logoPath.close()

    // Inner "e" cutout (counter) - uses even-odd fill rule
    logoPath.move(to: p(416.969, 441.344))

    logoPath.curve(to: p(452.625, 622.592),
                   controlPoint1: p(428.854, 514.048),
                   controlPoint2: p(428.854, 574.464))

    logoPath.curve(to: p(607.651, 496.64),
                   controlPoint1: p(523.937, 575.488),
                   controlPoint2: p(575.612, 533.504))

    logoPath.curve(to: p(658.81, 373.76),
                   controlPoint1: p(639.69, 458.752),
                   controlPoint2: p(656.743, 417.792))

    logoPath.curve(to: p(630.905, 287.744),
                   controlPoint1: p(658.81, 336.896),
                   controlPoint2: p(649.508, 308.224))

    logoPath.curve(to: p(556.493, 255.488),
                   controlPoint1: p(613.335, 266.24),
                   controlPoint2: p(588.531, 255.488))

    logoPath.curve(to: p(455.725, 309.248),
                   controlPoint1: p(516.186, 255.488),
                   controlPoint2: p(482.597, 273.408))

    logoPath.curve(to: p(416.969, 441.344),
                   controlPoint1: p(429.888, 345.088),
                   controlPoint2: p(416.969, 389.12))

    logoPath.close()

    // Use even-odd winding rule for the cutout
    logoPath.windingRule = .evenOdd
    logoPath.fill()

    image.unlockFocus()

    // Save as PNG
    if let tiffData = image.tiffRepresentation,
       let bitmap = NSBitmapImageRep(data: tiffData),
       let pngData = bitmap.representation(using: .png, properties: [:]) {
        try? pngData.write(to: URL(fileURLWithPath: outputPath))
        print("Created: \(outputPath)")
    }
}

// Generate all required sizes
let basePath = "/Users/kasa/Downloads/Projects/eva/eva/Assets.xcassets/AppIcon.appiconset"

let sizes = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

for (size, filename) in sizes {
    createAppIcon(size: size, outputPath: "\(basePath)/\(filename)")
}

print("Done! Generated all app icons with new brand colors.")
