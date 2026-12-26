import AppKit
import SwiftUI

/// The five colors of the carte de chaleur: level 0 is an empty case (a day
/// with no activity), levels 1 to 4 run from the palest to the deepest orange.
///
/// The palette stays Claude orange whatever accent people pick: the map is the
/// face of the app, and each step was tuned to stay apart from its neighbors.
/// A palette derived from any of the twelve accents could not promise that
/// (yellow and graphite would merge). See design/DESIGN-SYSTEM.md.
///
///     rect.fill(HeatmapPalette.fill(level: level))
///     rect.overlay(HeatmapPalette.outline(level: level).map { shape.strokeBorder($0, lineWidth: 1) })
///
/// Four values per level (light, dark, Increase Contrast in each). The empty
/// case is translucent, so it never merges with the window background. With
/// Increase Contrast on, `outline(level:)` gives every case a contour, as
/// S-004 asks; otherwise it is clear. The hex tables are read by
/// design/palette_sheet.py to draw design/palette.png: keep their format.
public enum HeatmapPalette {
    /// Level 0 (empty) then levels 1 to 4.
    public static let levels = 0...4

    /// Corner radius of a case, in points.
    public static let caseRadius: CGFloat = 2

    // Fills of levels 1 to 4 (opaque), one array per line.
    public static let lightFill: [UInt32] = [0xF0AC8E, 0xE58A63, 0xC95F3A, 0x8F3A20]
    public static let darkFill: [UInt32] = [0x7B4A37, 0xA55639, 0xD0693F, 0xF7A07A]
    public static let lightHCFill: [UInt32] = [0xEE9A78, 0xE0794F, 0xB84C28, 0x6E2B16]
    public static let darkHCFill: [UInt32] = [0x8C5239, 0xB35E3C, 0xE57C52, 0xFFB794]
    // Level 0 (empty) is not a fixed color: it is a warm ink laid over whatever
    // is behind (window gray, white, card), so it stays about 1.2:1 or more from
    // any background. Order: light, dark, light HC, dark HC.
    public static let emptyInk: [UInt32] = [0x2B1D14, 0xFFEBDD, 0x2B1D14, 0xFFEBDD]
    public static let emptyAlpha: [Double] = [0.11, 0.10, 0.14, 0.14]
    // Contours, used in Increase Contrast only. Empty cases get a gray one.
    public static let lightHCOutline: [UInt32] = [0x6E6762, 0x5A2813, 0x5A2813, 0x3F1A0A, 0x2B1106]
    public static let darkHCOutline: [UInt32] = [0x9A948F, 0xFFD9C6, 0xFFD9C6, 0xFFE8DC, 0xFFFFFF]

    /// The fill of a case. 0 is empty, 1 to 4 are the four oranges. Out of range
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
        contrast == .increased ? outline(level: level) : nil
    }

    private static func clamp(_ level: Int) -> Int { min(max(level, 0), 4) }
}
