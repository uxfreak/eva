//
//  EvaLogo.swift
//  eva
//
//  Stylized "e" logo shape with built-in padding
//

import SwiftUI

// MARK: - Eva Logo Shape

struct EvaLogoShape: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 1024.0

        var path = Path()

        // Outer "e" shape (with built-in ~128px padding in 1024x1024 viewBox)
        path.move(to: CGPoint(x: 128.62 * scale, y: 766.976 * scale))

        path.addCurve(
            to: CGPoint(x: 224.736 * scale, y: 731.648 * scale),
            control1: CGPoint(x: 154.458 * scale, y: 758.784 * scale),
            control2: CGPoint(x: 186.497 * scale, y: 747.008 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 333.255 * scale, y: 680.96 * scale),
            control1: CGPoint(x: 262.976 * scale, y: 715.264 * scale),
            control2: CGPoint(x: 299.149 * scale, y: 698.368 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 282.096 * scale, y: 453.632 * scale),
            control1: CGPoint(x: 299.149 * scale, y: 615.424 * scale),
            control2: CGPoint(x: 282.096 * scale, y: 539.648 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 317.752 * scale, y: 286.208 * scale),
            control1: CGPoint(x: 282.096 * scale, y: 390.144 * scale),
            control2: CGPoint(x: 293.981 * scale, y: 334.336 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 416.969 * scale, y: 171.008 * scale),
            control1: CGPoint(x: 341.523 * scale, y: 237.056 * scale),
            control2: CGPoint(x: 374.595 * scale, y: 198.656 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 561.143 * scale, y: 128 * scale),
            control1: CGPoint(x: 459.343 * scale, y: 142.336 * scale),
            control2: CGPoint(x: 507.401 * scale, y: 128 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 682.064 * scale, y: 160.256 * scale),
            control1: CGPoint(x: 606.618 * scale, y: 128 * scale),
            control2: CGPoint(x: 646.925 * scale, y: 138.752 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 764.228 * scale, y: 246.272 * scale),
            control1: CGPoint(x: 717.203 * scale, y: 180.736 * scale),
            control2: CGPoint(x: 744.591 * scale, y: 209.408 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 793.683 * scale, y: 373.76 * scale),
            control1: CGPoint(x: 783.864 * scale, y: 283.136 * scale),
            control2: CGPoint(x: 793.683 * scale, y: 325.632 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 530.138 * scale, y: 722.432 * scale),
            control1: CGPoint(x: 789.549 * scale, y: 496.64 * scale),
            control2: CGPoint(x: 701.7 * scale, y: 612.864 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 672.762 * scale, y: 765.44 * scale),
            control1: CGPoint(x: 564.244 * scale, y: 751.104 * scale),
            control2: CGPoint(x: 611.785 * scale, y: 765.44 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 762.677 * scale, y: 753.152 * scale),
            control1: CGPoint(x: 702.734 * scale, y: 765.44 * scale),
            control2: CGPoint(x: 732.706 * scale, y: 761.344 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 849.492 * scale, y: 719.36 * scale),
            control1: CGPoint(x: 792.649 * scale, y: 744.96 * scale),
            control2: CGPoint(x: 821.587 * scale, y: 733.696 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 883.598 * scale, y: 770.048 * scale),
            control1: CGPoint(x: 864.995 * scale, y: 730.624 * scale),
            control2: CGPoint(x: 876.363 * scale, y: 747.52 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 896 * scale, y: 833.024 * scale),
            control1: CGPoint(x: 891.866 * scale, y: 791.552 * scale),
            control2: CGPoint(x: 896 * scale, y: 812.544 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 787.482 * scale, y: 879.104 * scale),
            control1: CGPoint(x: 861.894 * scale, y: 852.48 * scale),
            control2: CGPoint(x: 825.721 * scale, y: 867.84 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 666.561 * scale, y: 896 * scale),
            control1: CGPoint(x: 749.242 * scale, y: 890.368 * scale),
            control2: CGPoint(x: 708.935 * scale, y: 896 * scale)
        )

        path.addLine(to: CGPoint(x: 665.011 * scale, y: 896 * scale))

        path.addCurve(
            to: CGPoint(x: 514.635 * scale, y: 868.352 * scale),
            control1: CGPoint(x: 611.268 * scale, y: 896 * scale),
            control2: CGPoint(x: 561.143 * scale, y: 886.784 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 404.567 * scale, y: 788.48 * scale),
            control1: CGPoint(x: 469.161 * scale, y: 848.896 * scale),
            control2: CGPoint(x: 432.472 * scale, y: 822.272 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 282.096 * scale, y: 845.312 * scale),
            control1: CGPoint(x: 366.327 * scale, y: 807.936 * scale),
            control2: CGPoint(x: 325.503 * scale, y: 826.88 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 173.578 * scale, y: 885.248 * scale),
            control1: CGPoint(x: 239.722 * scale, y: 862.72 * scale),
            control2: CGPoint(x: 203.549 * scale, y: 876.032 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 137.922 * scale, y: 834.56 * scale),
            control1: CGPoint(x: 157.042 * scale, y: 870.912 * scale),
            control2: CGPoint(x: 145.156 * scale, y: 854.016 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 128.62 * scale, y: 766.976 * scale),
            control1: CGPoint(x: 129.654 * scale, y: 815.104 * scale),
            control2: CGPoint(x: 126.553 * scale, y: 792.576 * scale)
        )

        // Inner "e" cutout (counter)
        path.move(to: CGPoint(x: 416.969 * scale, y: 441.344 * scale))

        path.addCurve(
            to: CGPoint(x: 452.625 * scale, y: 622.592 * scale),
            control1: CGPoint(x: 428.854 * scale, y: 514.048 * scale),
            control2: CGPoint(x: 428.854 * scale, y: 574.464 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 607.651 * scale, y: 496.64 * scale),
            control1: CGPoint(x: 523.937 * scale, y: 575.488 * scale),
            control2: CGPoint(x: 575.612 * scale, y: 533.504 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 658.81 * scale, y: 373.76 * scale),
            control1: CGPoint(x: 639.69 * scale, y: 458.752 * scale),
            control2: CGPoint(x: 656.743 * scale, y: 417.792 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 630.905 * scale, y: 287.744 * scale),
            control1: CGPoint(x: 658.81 * scale, y: 336.896 * scale),
            control2: CGPoint(x: 649.508 * scale, y: 308.224 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 556.493 * scale, y: 255.488 * scale),
            control1: CGPoint(x: 613.335 * scale, y: 266.24 * scale),
            control2: CGPoint(x: 588.531 * scale, y: 255.488 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 455.725 * scale, y: 309.248 * scale),
            control1: CGPoint(x: 516.186 * scale, y: 255.488 * scale),
            control2: CGPoint(x: 482.597 * scale, y: 273.408 * scale)
        )

        path.addCurve(
            to: CGPoint(x: 416.969 * scale, y: 441.344 * scale),
            control1: CGPoint(x: 429.888 * scale, y: 345.088 * scale),
            control2: CGPoint(x: 416.969 * scale, y: 389.12 * scale)
        )

        return path
    }
}

// MARK: - Eva Logo View

struct EvaLogo: View {
    var size: CGFloat = 42
    var foregroundColor: Color = EvaColors.royalGold
    var backgroundColor: Color = EvaColors.midnightViolet
    var cornerRadius: CGFloat? = nil // nil = circle

    var body: some View {
        ZStack {
            if let radius = cornerRadius {
                RoundedRectangle(cornerRadius: radius)
                    .fill(backgroundColor)
            } else {
                Circle()
                    .fill(backgroundColor)
            }

            EvaLogoShape()
                .fill(foregroundColor)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Preview

// Previews need Xcode's macro plugins; the command-line build compiles Release.
#if DEBUG
#Preview {
    HStack(spacing: 20) {
        EvaLogo(size: 64)
        EvaLogo(size: 64, foregroundColor: EvaColors.honeydew, backgroundColor: EvaColors.inkBlack)
        EvaLogo(size: 64, cornerRadius: 12)
    }
    .padding()
    .background(.black)
}
#endif
