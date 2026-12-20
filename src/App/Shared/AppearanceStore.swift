import Foundation
import Observation
import SwiftUI
import UIKit

enum AppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum ThemePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case evergreen
    case ocean
    case indigo
    case ember
    case rose
    case graphite

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .evergreen: "Evergreen"
        case .ocean: "Ocean"
        case .indigo: "Indigo"
        case .ember: "Ember"
        case .rose: "Rose"
        case .graphite: "Graphite"
        }
    }

    var subtitle: String {
        switch self {
        case .evergreen: "Classic forest"
        case .ocean: "Deep marine"
        case .indigo: "Royal violet"
        case .ember: "Warm copper"
        case .rose: "Rich berry"
        case .graphite: "Neutral slate"
        }
    }

    private struct Palette {
        let accent: Color
        let onAccent: Color
        let heroSurface: Color
        let heroHighlight: Color
        let paper: Color
        let card: Color
    }

    private static let palettes: [ThemePreset: Palette] = [
        .evergreen: Palette(
            accent: Color("AccentColor"),
            onAccent: dynamicColor(light: .white, dark: UIColor(red: 0.03, green: 0.19, blue: 0.15, alpha: 1)),
            heroSurface: Color("Evergreen"),
            heroHighlight: Color("Lime"),
            paper: Color("Paper"),
            card: Color("Card")
        ),
        .ocean: Palette(
            accent: dynamicColor(
                light: UIColor(red: 0.055, green: 0.369, blue: 0.549, alpha: 1),
                dark: UIColor(red: 0.478, green: 0.780, blue: 0.957, alpha: 1)
            ),
            onAccent: dynamicColor(light: .white, dark: UIColor(red: 0.04, green: 0.16, blue: 0.25, alpha: 1)),
            heroSurface: dynamicColor(
                light: UIColor(red: 0.055, green: 0.282, blue: 0.420, alpha: 1),
                dark: UIColor(red: 0.071, green: 0.212, blue: 0.314, alpha: 1)
            ),
            heroHighlight: dynamicColor(
                light: UIColor(red: 0.549, green: 0.886, blue: 1.0, alpha: 1),
                dark: UIColor(red: 0.549, green: 0.886, blue: 1.0, alpha: 1)
            ),
            paper: dynamicColor(
                light: UIColor(red: 0.949, green: 0.965, blue: 0.976, alpha: 1),
                dark: UIColor(red: 0.055, green: 0.082, blue: 0.106, alpha: 1)
            ),
            card: dynamicColor(
                light: .white,
                dark: UIColor(red: 0.094, green: 0.137, blue: 0.173, alpha: 1)
            )
        ),
        .indigo: Palette(
            accent: dynamicColor(
                light: UIColor(red: 0.275, green: 0.271, blue: 0.710, alpha: 1),
                dark: UIColor(red: 0.659, green: 0.682, blue: 1.0, alpha: 1)
            ),
            onAccent: dynamicColor(light: .white, dark: UIColor(red: 0.10, green: 0.10, blue: 0.30, alpha: 1)),
            heroSurface: dynamicColor(
                light: UIColor(red: 0.192, green: 0.188, blue: 0.522, alpha: 1),
                dark: UIColor(red: 0.145, green: 0.149, blue: 0.369, alpha: 1)
            ),
            heroHighlight: dynamicColor(
                light: UIColor(red: 0.773, green: 0.792, blue: 1.0, alpha: 1),
                dark: UIColor(red: 0.773, green: 0.792, blue: 1.0, alpha: 1)
            ),
            paper: dynamicColor(
                light: UIColor(red: 0.957, green: 0.957, blue: 0.976, alpha: 1),
                dark: UIColor(red: 0.071, green: 0.071, blue: 0.114, alpha: 1)
            ),
            card: dynamicColor(
                light: .white,
                dark: UIColor(red: 0.110, green: 0.114, blue: 0.180, alpha: 1)
            )
        ),
        .ember: Palette(
            accent: dynamicColor(
                light: UIColor(red: 0.702, green: 0.278, blue: 0.071, alpha: 1),
                dark: UIColor(red: 1.0, green: 0.690, blue: 0.478, alpha: 1)
            ),
            onAccent: dynamicColor(light: .white, dark: UIColor(red: 0.27, green: 0.10, blue: 0.03, alpha: 1)),
            heroSurface: dynamicColor(
                light: UIColor(red: 0.478, green: 0.192, blue: 0.078, alpha: 1),
                dark: UIColor(red: 0.349, green: 0.145, blue: 0.071, alpha: 1)
            ),
            heroHighlight: dynamicColor(
                light: UIColor(red: 1.0, green: 0.827, blue: 0.541, alpha: 1),
                dark: UIColor(red: 1.0, green: 0.827, blue: 0.541, alpha: 1)
            ),
            paper: dynamicColor(
                light: UIColor(red: 0.973, green: 0.961, blue: 0.949, alpha: 1),
                dark: UIColor(red: 0.098, green: 0.075, blue: 0.063, alpha: 1)
            ),
            card: dynamicColor(
                light: .white,
                dark: UIColor(red: 0.149, green: 0.114, blue: 0.098, alpha: 1)
            )
        ),
        .rose: Palette(
            accent: dynamicColor(
                light: UIColor(red: 0.659, green: 0.141, blue: 0.322, alpha: 1),
                dark: UIColor(red: 1.0, green: 0.620, blue: 0.737, alpha: 1)
            ),
            onAccent: dynamicColor(light: .white, dark: UIColor(red: 0.27, green: 0.05, blue: 0.13, alpha: 1)),
            heroSurface: dynamicColor(
                light: UIColor(red: 0.451, green: 0.106, blue: 0.239, alpha: 1),
                dark: UIColor(red: 0.329, green: 0.090, blue: 0.188, alpha: 1)
            ),
            heroHighlight: dynamicColor(
                light: UIColor(red: 1.0, green: 0.761, blue: 0.851, alpha: 1),
                dark: UIColor(red: 1.0, green: 0.761, blue: 0.851, alpha: 1)
            ),
            paper: dynamicColor(
                light: UIColor(red: 0.976, green: 0.953, blue: 0.961, alpha: 1),
                dark: UIColor(red: 0.102, green: 0.067, blue: 0.082, alpha: 1)
            ),
            card: dynamicColor(
                light: .white,
                dark: UIColor(red: 0.157, green: 0.106, blue: 0.129, alpha: 1)
            )
        ),
        .graphite: Palette(
            accent: dynamicColor(
                light: UIColor(red: 0.216, green: 0.255, blue: 0.318, alpha: 1),
                dark: UIColor(red: 0.796, green: 0.835, blue: 0.882, alpha: 1)
            ),
            onAccent: dynamicColor(light: .white, dark: UIColor(red: 0.08, green: 0.10, blue: 0.13, alpha: 1)),
            heroSurface: dynamicColor(
                light: UIColor(red: 0.153, green: 0.180, blue: 0.220, alpha: 1),
                dark: UIColor(red: 0.122, green: 0.145, blue: 0.180, alpha: 1)
            ),
            heroHighlight: dynamicColor(
                light: UIColor(red: 0.722, green: 0.925, blue: 0.843, alpha: 1),
                dark: UIColor(red: 0.722, green: 0.925, blue: 0.843, alpha: 1)
            ),
            paper: dynamicColor(
                light: UIColor(red: 0.957, green: 0.961, blue: 0.965, alpha: 1),
                dark: UIColor(red: 0.067, green: 0.075, blue: 0.086, alpha: 1)
            ),
            card: dynamicColor(
                light: .white,
                dark: UIColor(red: 0.110, green: 0.122, blue: 0.141, alpha: 1)
            )
        )
    ]

    private var palette: Palette {
        Self.palettes[self] ?? Self.palettes[.evergreen]!
    }

    var accentColor: Color { palette.accent }
    var onAccentColor: Color { palette.onAccent }
    var heroSurfaceColor: Color { palette.heroSurface }
    var heroHighlightColor: Color { palette.heroHighlight }
    var paperColor: Color { palette.paper }
    var cardColor: Color { palette.card }

    private static func dynamicColor(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }
}

@MainActor
@Observable
final class AppearanceStore {
    static let shared = AppearanceStore()

    enum Defaults {
        static let mode: AppearanceMode = .system
        static let preset: ThemePreset = .evergreen
    }

    enum StorageKey: String, CaseIterable {
        case mode = "appearance.mode"
        case preset = "appearance.preset"
    }

    @ObservationIgnored private let defaults: UserDefaults?
    @ObservationIgnored private var isPersisting = true

    var mode: AppearanceMode {
        didSet {
            guard isPersisting else { return }
            defaults?.set(mode.rawValue, forKey: StorageKey.mode.rawValue)
        }
    }

    var preset: ThemePreset {
        didSet {
            guard isPersisting else { return }
            defaults?.set(preset.rawValue, forKey: StorageKey.preset.rawValue)
        }
    }

    var isIsolated: Bool { defaults == nil }

    var accentColor: Color { preset.accentColor }
    var onAccentColor: Color { preset.onAccentColor }
    var heroSurfaceColor: Color { preset.heroSurfaceColor }
    var heroHighlightColor: Color { preset.heroHighlightColor }
    var paperColor: Color { preset.paperColor }
    var cardColor: Color { preset.cardColor }

    nonisolated static func isIsolated(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment["BRO_FINANCE_TEST_LEDGER"] != nil
    }

    static func defaultStorage(environment: [String: String] = ProcessInfo.processInfo.environment) -> UserDefaults? {
        isIsolated(environment: environment) ? nil : .standard
    }

    convenience init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.init(defaults: Self.defaultStorage(environment: environment))
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        if let rawMode = defaults?.string(forKey: StorageKey.mode.rawValue),
           let savedMode = AppearanceMode(rawValue: rawMode) {
            self.mode = savedMode
        } else {
            self.mode = Defaults.mode
        }
        if let rawPreset = defaults?.string(forKey: StorageKey.preset.rawValue),
           let savedPreset = ThemePreset(rawValue: rawPreset) {
            self.preset = savedPreset
        } else {
            self.preset = Defaults.preset
        }
    }

    func resolvedAccent(styleDebug: StyleDebugStore) -> Color {
        if styleDebug.showOverlay && styleDebug.accentPreset != .evergreen {
            return styleDebug.accentColor
        }
        return preset.accentColor
    }

    func resolvedOnAccent(styleDebug: StyleDebugStore) -> Color {
        if styleDebug.showOverlay && styleDebug.accentPreset != .evergreen {
            return styleDebug.onAccentColor
        }
        return preset.onAccentColor
    }

    func selectPreset(_ newPreset: ThemePreset, styleDebug: StyleDebugStore? = nil) {
        preset = newPreset
        if let styleDebug, styleDebug.accentPreset != .evergreen {
            styleDebug.accentPreset = .evergreen
        }
    }

    func resetDefaults() {
        isPersisting = false
        mode = Defaults.mode
        preset = Defaults.preset
        isPersisting = true
        for key in StorageKey.allCases {
            defaults?.removeObject(forKey: key.rawValue)
        }
    }
}
