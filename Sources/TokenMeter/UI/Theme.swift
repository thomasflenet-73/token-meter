import TokenMeterUI
import AppKit
import Observation
import SwiftUI

/// One accent color in three shades. Everything else is Apple's look.
/// People pick the accent in Réglages > Apparence (AppearanceSettings.swift).
/// Light and dark mode follow the Mac: there is no app-specific mode setting.
///   APP_ACCENT=mint TokenMeter     run with another accent, to compare
struct Theme: Identifiable, Hashable {
    struct Shades: Hashable {
        let light: UInt32
        let base: UInt32
        let deep: UInt32
    }

    let id: String
    let name: String
    /// nil follows the accent color in System Settings.
    let shades: Shades?
    /// Text on the accent: white, or dark ink for bright accents like yellow.
    var darkText = false

    /// For `.tint`. nil keeps the system accent.
    var tint: Color? { shades.map { Color(hex: $0.base) } }
    /// The flat accent color.
    var accent: Color { tint ?? .accentColor }
    /// Accent-colored text and symbols on a plain or tinted background: the
    /// deep shade in light mode, the light shade in dark mode, so both read.
    var accentText: Color { shades.map { Color(light: $0.deep, dark: $0.light) } ?? .accentColor }
    /// Text and symbols on an accent fill.
    var onAccent: Color { darkText ? Color(hex: 0x16161C) : .white }

    static let all: [Theme] = [
        // Raspberry: the app's own accent and its default, the color of its icon and
        // its heatmap. No agent's brand color. It takes the place of the pink, too close.
        Theme(id: "raspberry", name: String(localized: "Raspberry", comment: "Accent color: the app's own, a deep pink"), shades: .init(light: 0xFF93B2, base: 0xD43877, deep: 0xA82058)),
        Theme(id: "system", name: String(localized: "System", comment: "Accent color: the one set in System Settings"), shades: nil),
        Theme(id: "blue", name: String(localized: "Blue", comment: "Accent color"), shades: .init(light: 0x7CC0FF, base: 0x0A84FF, deep: 0x0064D2)),
        Theme(id: "indigo", name: String(localized: "Indigo", comment: "Accent color"), shades: .init(light: 0xA5ADFF, base: 0x5E6AD2, deep: 0x4650B8)),
        Theme(id: "violet", name: String(localized: "Purple", comment: "Accent color"), shades: .init(light: 0xB9A6FF, base: 0x7B5CFF, deep: 0x6342E6)),
        Theme(id: "red", name: String(localized: "Red", comment: "Accent color"), shades: .init(light: 0xFF8A9A, base: 0xE11D48, deep: 0xBE123C)),
        Theme(id: "orange", name: String(localized: "Orange", comment: "Accent color"), shades: .init(light: 0xFFB87A, base: 0xF97316, deep: 0xC2410C)),
        Theme(id: "yellow", name: String(localized: "Yellow", comment: "Accent color"), shades: .init(light: 0xFFE17A, base: 0xF5B800, deep: 0x946800), darkText: true),
        Theme(id: "mint", name: String(localized: "Mint", comment: "Accent color"), shades: .init(light: 0x8EEBC4, base: 0x2BC48A, deep: 0x0F7A55), darkText: true),
        Theme(id: "teal", name: String(localized: "Teal", comment: "Accent color"), shades: .init(light: 0x8BE9F5, base: 0x06B6D4, deep: 0x0E7490), darkText: true),
        Theme(id: "graphite", name: String(localized: "Graphite", comment: "Accent color"), shades: .init(light: 0xC7C7CC, base: 0x7C7C84, deep: 0x55555C)),
    ]
}

/// The chosen accent, saved in UserDefaults. Views that read `theme` redraw
/// when it changes.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    /// The accent the app ships with, whatever accent the Mac uses. People change
    /// it in Réglages > Apparence; "system" follows the Mac's accent instead. A
    /// saved accent that no longer exists falls back to it.
    static let defaultID = "raspberry"

    /// Not used: the app's color is a regular theme ("raspberry") and the
    /// default, so it shows whatever the Mac's accent is. This hook would show
    /// a brand color on the "system" choice while the Mac is Multicolor. Example:
    /// Theme(id: "brand", name: "Brand", shades: .init(light: 0x8EEBC4, base: 0x2BC48A, deep: 0x0F7A55), darkText: true)
    static let brand: Theme? = nil

    var themeID: String {
        didSet { UserDefaults.standard.set(themeID, forKey: "appearance.accent") }
    }

    /// The snapshots show every page with Increase Contrast without touching the
    /// setting of this Mac. Never set outside `Snapshot`.
    var samplesIncreasedContrast = false

    /// True while the Mac's accent is Multicolor.
    private(set) var macIsMulticolor = ThemeStore.readMulticolor()

    var theme: Theme {
        let chosen = Theme.all.first { $0.id == themeID } ?? Theme.all[0]
        if chosen.id == "system", macIsMulticolor, let brand = Self.brand {
            return Theme(id: "system", name: chosen.name, shades: brand.shades, darkText: brand.darkText)
        }
        return chosen
    }

    private init() {
        themeID = ProcessInfo.processInfo.environment["APP_ACCENT"]
            ?? UserDefaults.standard.string(forKey: "appearance.accent") ?? Self.defaultID
        NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.macIsMulticolor = ThemeStore.readMulticolor() }
        }
    }

    /// The Mac stores no accent number while the accent is Multicolor.
    private static func readMulticolor() -> Bool {
        UserDefaults.standard.object(forKey: "AppleAccentColor") == nil
    }
}

/// Accent tokens for views. Never hard-code an accent hex in a view.
enum Palette {
    static var accent: Color { ThemeStore.shared.theme.accent }
    static var accentText: Color { ThemeStore.shared.theme.accentText }
    static var onAccent: Color { ThemeStore.shared.theme.onAccent }
}

extension View {
    /// Applies the chosen accent to everything below. Put it on every scene's root.
    func themed() -> some View {
        modifier(Themed())
    }
}

private struct Themed: ViewModifier {
    private var store = ThemeStore.shared

    func body(content: Content) -> some View {
        content
            .tint(store.theme.tint)
            // The Mac's own setting passes untouched, except in the snapshots that stand for it.
            .transformEnvironment(\._colorSchemeContrast) { if store.samplesIncreasedContrast { $0 = .increased } }
    }
}
