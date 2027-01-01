import AppKit
import SwiftUI

/// The five colors of the carte de chaleur: level 0 is an empty case (a day
/// with no activity), levels 1 to 4 run from the palest to the deepest raspberry.
///
/// The palette stays raspberry whatever accent people pick: the map is the
/// face of the app, and each step was tuned to stay apart from its neighbors.
/// A palette derived from any of the accents could not promise that
/// (yellow and graphite would merge).
///
///     rect.fill(HeatmapPalette.fill(level: level))
///     rect.overlay(HeatmapPalette.outline(level: level).map { shape.strokeBorder($0, lineWidth: 1) })
///
/// Four values per level (light, dark, Increase Contrast in each). The empty
/// case is translucent, so it never merges with the window background. With
/// Increase Contrast on, `outline(level:)` gives every case a contour;
/// otherwise it is clear.
public enum HeatmapPalette {
    /// Level 0 (empty) then levels 1 to 4.
    public static let levels = 0...4

    /// Corner radius of a case, in points.
    public static let caseRadius: CGFloat = 2

    // Levels 1 to 4: light, dark, then the same two with Increase Contrast.
    public static let lightFill: [UInt32] = [0xF7A2B9, 0xEC7C9E, 0xCF4F7B, 0x932D52]
    public static let darkFill: [UInt32] = [0x7F4355, 0xAA4A69, 0xD75883, 0xFF93B2]
    public static let lightHCFill: [UInt32] = [0xF58EAC, 0xE76992, 0xBD3A6B, 0x71203E]
    public static let darkHCFill: [UInt32] = [0x91495F, 0xB95173, 0xEC6C95, 0xFFB0C5]
    // Level 0 (empty) is not a fixed color: it is a faint ink laid over whatever
    // is behind (window gray, white, card), so it stays about 1.2:1 or more from
    // any background. Order: light, dark, light HC, dark HC.
    public static let emptyInk: [UInt32] = [0x26181D, 0xFFE9EF, 0x26181D, 0xFFE9EF]
    public static let emptyAlpha: [Double] = [0.11, 0.10, 0.14, 0.14]
    // Contours, used in Increase Contrast only. Empty cases get a gray one.
    public static let lightHCOutline: [UInt32] = [0x6E6568, 0x5A1833, 0x5A1833, 0x3F0F23, 0x2B0716]
    public static let darkHCOutline: [UInt32] = [0x9A9094, 0xFFD3DF, 0xFFD3DF, 0xFFE5EC, 0xFFFFFF]

    /// The fill of a case. 0 is empty, 1 to 4 are the four colors. Out of range
    /// values are clamped.
    public static func fill(level: Int) -> Color {
        let i = clamp(level)
        if i == 0 {
            let ink = emptyInk.map { NSColor(hex: $0) }
            return Color(nsColor: NSColor(name: nil) { appearance in
                switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                                   .accessibilityHighContrastDarkAqua]) {
                case .darkAqua: ink[1].withAlphaComponent(emptyAlpha[1])
                case .accessibilityHighContrastAqua: ink[2].withAlphaComponent(emptyAlpha[2])
                case .accessibilityHighContrastDarkAqua: ink[3].withAlphaComponent(emptyAlpha[3])
                default: ink[0].withAlphaComponent(emptyAlpha[0])
                }
            })
        }
        return Color(light: lightFill[i - 1], dark: darkFill[i - 1],
                     highContrastLight: lightHCFill[i - 1], highContrastDark: darkHCFill[i - 1])
    }

    /// The contour of a case, clear unless Increase Contrast is on. Never nil
    /// for a level in 0...4; nil for any other value.
    public static func outline(level: Int) -> Color? {
        guard levels.contains(level) else { return nil }
        let light = NSColor(hex: lightHCOutline[level]), dark = NSColor(hex: darkHCOutline[level])
        return Color(nsColor: NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                               .accessibilityHighContrastDarkAqua]) {
            case .accessibilityHighContrastAqua: light
            case .accessibilityHighContrastDarkAqua: dark
            default: .clear
            }
        })
    }

    /// The contour when the view already knows the contrast setting
    /// (`@Environment(\.colorSchemeContrast)`): nil in the standard setting, so
    /// no stroke is drawn at all.
    public static func outline(level: Int, contrast: ColorSchemeContrast) -> Color? {
        guard contrast == .increased, levels.contains(level) else { return nil }
        return Color(light: lightHCOutline[level], dark: darkHCOutline[level])
    }

    /// The fill, same idea. SwiftUI may resolve a color with the plain light or
    /// dark appearance even when its contrast is increased, and the
    /// high-contrast values would then never show: a view that knows picks them.
    public static func fill(level: Int, contrast: ColorSchemeContrast) -> Color {
        let i = clamp(level)
        guard contrast == .increased, i > 0 else { return fill(level: level) }
        return Color(light: lightHCFill[i - 1], dark: darkHCFill[i - 1])
    }

    private static func clamp(_ level: Int) -> Int { min(max(level, 0), 4) }
}
