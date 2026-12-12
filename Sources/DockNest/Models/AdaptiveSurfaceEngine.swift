import AppKit
import Foundation
import SwiftUI

/// Pure sRGB color value with WCAG 2.1 luminance/contrast math and Hue-Collision Guard.
struct DockRGBColor: Equatable, Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    static let black = DockRGBColor(red: 0, green: 0, blue: 0)
    static let white = DockRGBColor(red: 1, green: 1, blue: 1)
    static let darkInk = DockRGBColor(red: 17.0 / 255.0, green: 24.0 / 255.0, blue: 39.0 / 255.0)
    static let defaultBadgeRed = DockRGBColor(red: 0.82, green: 0.13, blue: 0.17)
    static let defaultDarkSmoke = DockRGBColor(red: 0.09, green: 0.12, blue: 0.18)

    init(red: Double, green: Double, blue: Double) {
        self.red = min(1.0, max(0.0, red))
        self.green = min(1.0, max(0.0, green))
        self.blue = min(1.0, max(0.0, blue))
    }

    init?(hex raw: String) {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        if cleaned.count == 3 {
            cleaned = cleaned.map { "\($0)\($0)" }.joined()
        }
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }

    init(nsColor: NSColor) {
        let converted = nsColor.usingColorSpace(.sRGB) ?? nsColor.usingColorSpace(.deviceRGB) ?? nsColor
        self.init(
            red: Double(converted.redComponent),
            green: Double(converted.greenComponent),
            blue: Double(converted.blueComponent)
        )
    }

    static func normalizedHex(_ raw: String?) -> String? {
        guard let raw, let parsed = DockRGBColor(hex: raw) else { return nil }
        return parsed.hexString
    }

    static func hexFromSwiftUIColor(_ color: Color) -> String? {
        DockRGBColor(nsColor: NSColor(color)).hexString
    }

    var hexString: String {
        String(
            format: "#%02X%02X%02X",
            Int((red * 255.0).rounded()),
            Int((green * 255.0).rounded()),
            Int((blue * 255.0).rounded())
        )
    }

    var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: 1.0)
    }

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }

    /// WCAG 2.1 relative luminance.
    var relativeLuminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Use the more legible foreground even on mid-gray surfaces.
    var isLightSurface: Bool {
        contrast(with: .black) >= contrast(with: .white)
    }

    func contrast(with other: DockRGBColor) -> Double {
        let l1 = relativeLuminance
        let l2 = other.relativeLuminance
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    func mixed(with other: DockRGBColor, weight: Double) -> DockRGBColor {
        let t = min(1.0, max(0.0, weight))
        return DockRGBColor(
            red: red + (other.red - red) * t,
            green: green + (other.green - green) * t,
            blue: blue + (other.blue - blue) * t
        )
    }

    var hsl: (h: Double, s: Double, l: Double) {
        let mx = max(red, max(green, blue))
        let mn = min(red, min(green, blue))
        let d = mx - mn
        let l = (mx + mn) * 0.5
        if d <= 0.0001 { return (0, 0, l) }
        let s = d / (1.0 - abs(2.0 * l - 1.0))
        var h: Double
        if mx == red {
            h = 60.0 * (((green - blue) / d).truncatingRemainder(dividingBy: 6.0))
        } else if mx == green {
            h = 60.0 * (((blue - red) / d) + 2.0)
        } else {
            h = 60.0 * (((red - green) / d) + 4.0)
        }
        if h < 0 { h += 360.0 }
        return (h, min(1.0, max(0.0, s)), min(1.0, max(0.0, l)))
    }

    static func fromHSL(h: Double, s: Double, l: Double) -> DockRGBColor {
        let hue = ((h.truncatingRemainder(dividingBy: 360.0)) + 360.0).truncatingRemainder(dividingBy: 360.0)
        let sat = min(1.0, max(0.0, s))
        let lig = min(1.0, max(0.0, l))
        if sat <= 0.0001 { return DockRGBColor(red: lig, green: lig, blue: lig) }
        let c = (1.0 - abs(2.0 * lig - 1.0)) * sat
        let x = c * (1.0 - abs(((hue / 60.0).truncatingRemainder(dividingBy: 2.0)) - 1.0))
        let m = lig - c * 0.5
        let (r1, g1, b1): (Double, Double, Double)
        switch hue {
        case 0..<60: (r1, g1, b1) = (c, x, 0)
        case 60..<120: (r1, g1, b1) = (x, c, 0)
        case 120..<180: (r1, g1, b1) = (0, c, x)
        case 180..<240: (r1, g1, b1) = (0, x, c)
        case 240..<300: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        return DockRGBColor(red: r1 + m, green: g1 + m, blue: b1 + m)
    }

    static func hueDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 360.0)
        return min(d, 360.0 - d)
    }

    static func solveContrast(
        on bg: DockRGBColor,
        base: DockRGBColor,
        minContrast: Double,
        preferDarker: Bool
    ) -> DockRGBColor {
        if bg.contrast(with: base) >= minContrast { return base }
        let baseHSL = base.hsl
        func search(darker: Bool) -> DockRGBColor {
            var lo = darker ? 0.03 : baseHSL.l
            var hi = darker ? baseHSL.l : 0.97
            var best = fromHSL(h: baseHSL.h, s: baseHSL.s, l: darker ? 0.03 : 0.97)
            for _ in 0..<14 {
                let mid = (lo + hi) * 0.5
                let cand = fromHSL(h: baseHSL.h, s: baseHSL.s, l: mid)
                if bg.contrast(with: cand) >= minContrast {
                    best = cand
                    if darker { lo = mid } else { hi = mid }
                } else {
                    if darker { hi = mid } else { lo = mid }
                }
            }
            return best
        }
        let primary = search(darker: preferDarker)
        if bg.contrast(with: primary) >= minContrast { return primary }
        let alt = search(darker: !preferDarker)
        if bg.contrast(with: alt) >= minContrast { return alt }
        return bg.isLightSurface ? .black : .white
    }
}

enum StudioThemeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case followSystem = "followSystem"
    case light = "light"
    case dark = "dark"
    case followDock = "followDock"

    var id: String { rawValue }
}

/// 4-layer WCAG adaptive surface palette for Dock bar & Folder Popovers.
struct AdaptiveSurfacePalette: Equatable, Sendable {
    let baseSurface: DockRGBColor
    let isLight: Bool
    let inkPrimary: DockRGBColor
    let inkSecondary: DockRGBColor
    let inkMuted: DockRGBColor
    let runningDot: DockRGBColor
    let divider: DockRGBColor
    let badgeFill: DockRGBColor
    let badgeText: DockRGBColor
    let badgeHalo: DockRGBColor
    let badgeCollisionShifted: Bool

    init(baseSurface: DockRGBColor) {
        self.baseSurface = baseSurface
        let light = baseSurface.isLightSurface
        self.isLight = light

        let targetInk: DockRGBColor = light ? (baseSurface.contrast(with: .darkInk) >= 4.5 ? .darkInk : .black) : .white
        func readable(_ weight: Double) -> DockRGBColor {
            let mixed = baseSurface.mixed(with: targetInk, weight: weight)
            return baseSurface.contrast(with: mixed) >= 4.5 ? mixed : targetInk
        }
        self.inkPrimary = targetInk
        self.inkSecondary = readable(light ? 0.76 : 0.78)
        self.inkMuted = readable(light ? 0.64 : 0.62)
        self.runningDot = light ? baseSurface.mixed(with: .darkInk, weight: 0.76) : baseSurface.mixed(with: .white, weight: 0.88)
        self.divider = baseSurface.mixed(with: targetInk, weight: light ? 0.22 : 0.28)

        // Keep the unread badge legible on similarly colored backgrounds.
        let bgHSL = baseSurface.hsl
        let redBase = DockRGBColor.defaultBadgeRed
        let redHSL = redBase.hsl
        let rgbDist = sqrt(
            pow(baseSurface.red - redBase.red, 2)
                + pow(baseSurface.green - redBase.green, 2)
                + pow(baseSurface.blue - redBase.blue, 2)
        )
        let collidesWithRed = bgHSL.s >= 0.28
            && bgHSL.l > 0.08
            && bgHSL.l < 0.92
            && DockRGBColor.hueDistance(bgHSL.h, redHSL.h) < 38.0
            && (baseSurface.contrast(with: redBase) < 3.6 || rgbDist < 0.36)

        if collidesWithRed {
            let fallback = light
                ? DockRGBColor(red: 0.35, green: 0.11, blue: 0.53)  // high-contrast deep violet
                : DockRGBColor(red: 0.99, green: 0.88, blue: 0.28)  // high-contrast luminous amber
            let resolved = DockRGBColor.solveContrast(on: baseSurface, base: fallback, minContrast: 4.5, preferDarker: light)
            self.badgeFill = resolved
            self.badgeText = resolved.isLightSurface ? .black : .white
            self.badgeHalo = resolved.isLightSurface ? .darkInk : .white
            self.badgeCollisionShifted = true
        } else {
            self.badgeFill = redBase
            self.badgeText = .white
            self.badgeHalo = .white
            self.badgeCollisionShifted = false
        }
    }
}

/// Studio window 4-way adaptive palette (`followSystem / light / dark / followDock`).
struct AdaptiveStudioPalette: Equatable, Sendable {
    let mode: StudioThemeMode
    let isDark: Bool
    let backdropRGB: DockRGBColor
    let backdropAlpha: Double
    let cardFillRGB: DockRGBColor
    let cardFillAlpha: Double
    let isTintedFromDock: Bool

    var nsAppearanceName: NSAppearance.Name? {
        switch mode {
        case .followSystem:
            return nil
        case .light:
            return .aqua
        case .dark:
            return .darkAqua
        case .followDock:
            return isDark ? .darkAqua : .aqua
        }
    }

    init(mode: StudioThemeMode, systemIsDark: Bool, dockSurface: DockRGBColor) {
        self.mode = mode
        switch mode {
        case .followSystem:
            self.isDark = systemIsDark
            self.backdropRGB = systemIsDark
                ? DockRGBColor(red: 0.09, green: 0.11, blue: 0.15)
                : DockRGBColor(red: 0.96, green: 0.97, blue: 0.99)
            self.backdropAlpha = systemIsDark ? 0.72 : 0.76
            self.cardFillRGB = systemIsDark ? .white : .white
            self.cardFillAlpha = systemIsDark ? 0.07 : 0.62
            self.isTintedFromDock = false
        case .light:
            self.isDark = false
            self.backdropRGB = DockRGBColor(red: 0.96, green: 0.97, blue: 0.99)
            self.backdropAlpha = 0.84
            self.cardFillRGB = .white
            self.cardFillAlpha = 0.74
            self.isTintedFromDock = false
        case .dark:
            self.isDark = true
            self.backdropRGB = DockRGBColor(red: 0.08, green: 0.10, blue: 0.14)
            self.backdropAlpha = 0.84
            self.cardFillRGB = .white
            self.cardFillAlpha = 0.08
            self.isTintedFromDock = false
        case .followDock:
            let light = dockSurface.isLightSurface
            self.isDark = !light
            // Soften vivid custom dock surfaces slightly so Studio remains calm and legible
            let base = light
                ? dockSurface.mixed(with: .white, weight: 0.45)
                : dockSurface.mixed(with: DockRGBColor(red: 0.05, green: 0.07, blue: 0.10), weight: 0.35)
            self.backdropRGB = base
            self.backdropAlpha = 0.86
            self.cardFillRGB = light ? .white : base.mixed(with: .white, weight: 0.10)
            self.cardFillAlpha = light ? 0.72 : 0.52
            self.isTintedFromDock = true
        }
    }
}
