import Foundation
import SwiftUI
import Testing
import UIKit
@testable import BroFinance

private func makeIsolatedDefaults() -> (UserDefaults, String) {
    let suiteName = "bro-finance.appearanceTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
}

private struct RGBA: Equatable {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat
    let a: CGFloat
}

private func resolvedRGBA(_ color: Color, style: UIUserInterfaceStyle) -> RGBA {
    let traits = UITraitCollection(userInterfaceStyle: style)
    let resolved = UIColor(color).resolvedColor(with: traits)
    var r: CGFloat = 0
    var g: CGFloat = 0
    var b: CGFloat = 0
    var a: CGFloat = 0
    resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
    return RGBA(r: r, g: g, b: b, a: a)
}

private func hexRGBA(_ hex: UInt32) -> RGBA {
    RGBA(
        r: CGFloat((hex >> 16) & 0xFF) / 255.0,
        g: CGFloat((hex >> 8) & 0xFF) / 255.0,
        b: CGFloat(hex & 0xFF) / 255.0,
        a: 1.0
    )
}

private func expectColor(_ color: Color, matchesLight lightHex: UInt32, dark darkHex: UInt32, tolerance: CGFloat = 0.005) {
    let light = resolvedRGBA(color, style: .light)
    let expectedLight = hexRGBA(lightHex)
    #expect(abs(light.r - expectedLight.r) <= tolerance)
    #expect(abs(light.g - expectedLight.g) <= tolerance)
    #expect(abs(light.b - expectedLight.b) <= tolerance)
    #expect(abs(light.a - expectedLight.a) <= tolerance)

    let dark = resolvedRGBA(color, style: .dark)
    let expectedDark = hexRGBA(darkHex)
    #expect(abs(dark.r - expectedDark.r) <= tolerance)
    #expect(abs(dark.g - expectedDark.g) <= tolerance)
    #expect(abs(dark.b - expectedDark.b) <= tolerance)
    #expect(abs(dark.a - expectedDark.a) <= tolerance)
}

@Test @MainActor func appearanceStoreDefaultsPreserveV015Baseline() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = AppearanceStore(defaults: defaults)
    #expect(store.mode == .system)
    #expect(store.mode.colorScheme == nil)
    #expect(store.preset == .evergreen)
    #expect(store.isIsolated == false)
    expectColor(store.accentColor, matchesLight: 0x126451, dark: 0x98DFB9)
    expectColor(store.onAccentColor, matchesLight: 0xFFFFFF, dark: 0x083026)
    expectColor(store.heroSurfaceColor, matchesLight: 0x104F42, dark: 0x153F36)
    expectColor(store.heroHighlightColor, matchesLight: 0xC2EF93, dark: 0xC2EF93)
    expectColor(store.paperColor, matchesLight: 0xF5F6F2, dark: 0x101816)
    expectColor(store.cardColor, matchesLight: 0xFFFFFF, dark: 0x1B2723)
}

@Test @MainActor func broDesignDefaultPresetMatchesAccentColorAssetResolvedRGBA() throws {
    #expect(BroDesignDefaults.defaultPreset == .evergreen)
    #expect(AppearanceStore.Defaults.preset == BroDesignDefaults.defaultPreset)

    let assetColor = try #require(
        UIColor(named: "AccentColor", in: .main, compatibleWith: nil),
        "AccentColor.colorset must be bundled in bro-finance.app"
    )
    let presetPalette = BroDesignDefaults.defaultPreset.palette
    let tolerance: CGFloat = 0.005

    for style in [UIUserInterfaceStyle.light, .dark] {
        let assetResolved = resolvedRGBA(Color(uiColor: assetColor), style: style)
        let swiftUIResolved = resolvedRGBA(Color("AccentColor"), style: style)
        let tokenResolved = resolvedRGBA(Color(uiColor: presetPalette.accentUIColor), style: style)

        #expect(abs(assetResolved.r - tokenResolved.r) <= tolerance)
        #expect(abs(assetResolved.g - tokenResolved.g) <= tolerance)
        #expect(abs(assetResolved.b - tokenResolved.b) <= tolerance)
        #expect(abs(assetResolved.a - tokenResolved.a) <= tolerance)

        #expect(abs(swiftUIResolved.r - tokenResolved.r) <= tolerance)
        #expect(abs(swiftUIResolved.g - tokenResolved.g) <= tolerance)
        #expect(abs(swiftUIResolved.b - tokenResolved.b) <= tolerance)
        #expect(abs(swiftUIResolved.a - tokenResolved.a) <= tolerance)
    }

    expectColor(Color(uiColor: assetColor), matchesLight: 0x126451, dark: 0x98DFB9)
    expectColor(BroDesignDefaults.defaultPreset.accentColor, matchesLight: 0x126451, dark: 0x98DFB9)
}

@Test @MainActor func appearanceModesAndThemePresetsMetadataAndDynamicColors() {
    #expect(AppearanceMode.allCases.map(\.rawValue) == ["system", "light", "dark"])
    #expect(AppearanceMode.system.colorScheme == nil)
    #expect(AppearanceMode.light.colorScheme == .light)
    #expect(AppearanceMode.dark.colorScheme == .dark)
    for mode in AppearanceMode.allCases {
        #expect(mode.id == mode.rawValue)
        #expect(!mode.displayName.isEmpty)
        #expect(!mode.systemImage.isEmpty)
    }

    #expect(ThemePreset.allCases.map(\.rawValue) == ["evergreen", "ocean", "indigo", "ember", "rose", "graphite"])
    for preset in ThemePreset.allCases {
        #expect(preset.id == preset.rawValue)
        #expect(!preset.displayName.isEmpty)
        #expect(!preset.subtitle.isEmpty)
        let lightAccent = resolvedRGBA(preset.accentColor, style: .light)
        let darkAccent = resolvedRGBA(preset.accentColor, style: .dark)
        #expect(lightAccent != darkAccent)
        let lightOnAccent = resolvedRGBA(preset.onAccentColor, style: .light)
        let darkOnAccent = resolvedRGBA(preset.onAccentColor, style: .dark)
        #expect(lightOnAccent != darkOnAccent)
        _ = resolvedRGBA(preset.heroSurfaceColor, style: .light)
        _ = resolvedRGBA(preset.heroSurfaceColor, style: .dark)
        _ = resolvedRGBA(preset.heroHighlightColor, style: .light)
        _ = resolvedRGBA(preset.heroHighlightColor, style: .dark)
        let lightPaper = resolvedRGBA(preset.paperColor, style: .light)
        let darkPaper = resolvedRGBA(preset.paperColor, style: .dark)
        #expect(lightPaper != darkPaper)
        let lightCard = resolvedRGBA(preset.cardColor, style: .light)
        let darkCard = resolvedRGBA(preset.cardColor, style: .dark)
        #expect(lightCard != darkCard)
        #expect(darkPaper != darkCard)
    }

    // Non-evergreen presets must not stay stuck on evergreen's dark green surface.
    let evergreenDarkPaper = resolvedRGBA(ThemePreset.evergreen.paperColor, style: .dark)
    let evergreenDarkCard = resolvedRGBA(ThemePreset.evergreen.cardColor, style: .dark)
    for preset in ThemePreset.allCases where preset != .evergreen {
        #expect(resolvedRGBA(preset.paperColor, style: .dark) != evergreenDarkPaper)
        #expect(resolvedRGBA(preset.cardColor, style: .dark) != evergreenDarkCard)
    }
}

@Test @MainActor func appearanceStorePersistsAcrossInstancesAndHandlesCorruptValues() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let first = AppearanceStore(defaults: defaults)
    first.mode = .dark
    first.preset = .ocean

    let reloaded = AppearanceStore(defaults: defaults)
    #expect(reloaded.mode == .dark)
    #expect(reloaded.preset == .ocean)

    defaults.set("unknown-mode", forKey: AppearanceStore.StorageKey.mode.rawValue)
    defaults.set("unknown-preset", forKey: AppearanceStore.StorageKey.preset.rawValue)
    let fallback = AppearanceStore(defaults: defaults)
    #expect(fallback.mode == .system)
    #expect(fallback.preset == .evergreen)
}

@Test @MainActor func appearanceStoreIsolatesWhenTestLedgerEnvironmentIsSet() {
    #expect(AppearanceStore.isIsolated(environment: [:]) == false)
    #expect(AppearanceStore.isIsolated(environment: ["OTHER": "1"]) == false)
    #expect(AppearanceStore.isIsolated(environment: ["BRO_FINANCE_TEST_LEDGER": "temporary"]) == true)
    #expect(AppearanceStore.isIsolated(environment: ["BRO_FINANCE_TEST_LEDGER": ""]) == true)

    let standard = UserDefaults.standard
    let prevMode = standard.object(forKey: AppearanceStore.StorageKey.mode.rawValue)
    let prevPreset = standard.object(forKey: AppearanceStore.StorageKey.preset.rawValue)
    defer {
        if let prevMode { standard.set(prevMode, forKey: AppearanceStore.StorageKey.mode.rawValue) }
        else { standard.removeObject(forKey: AppearanceStore.StorageKey.mode.rawValue) }
        if let prevPreset { standard.set(prevPreset, forKey: AppearanceStore.StorageKey.preset.rawValue) }
        else { standard.removeObject(forKey: AppearanceStore.StorageKey.preset.rawValue) }
    }

    standard.removeObject(forKey: AppearanceStore.StorageKey.mode.rawValue)
    standard.removeObject(forKey: AppearanceStore.StorageKey.preset.rawValue)

    let isolated = AppearanceStore(environment: ["BRO_FINANCE_TEST_LEDGER": "test-run"])
    #expect(isolated.isIsolated)
    #expect(isolated.mode == .system)
    #expect(isolated.preset == .evergreen)

    isolated.mode = .dark
    isolated.preset = .ember
    #expect(isolated.mode == .dark)
    #expect(isolated.preset == .ember)
    #expect(standard.object(forKey: AppearanceStore.StorageKey.mode.rawValue) == nil)
    #expect(standard.object(forKey: AppearanceStore.StorageKey.preset.rawValue) == nil)
}

@Test @MainActor func allSixPresetsPinLiteralLightAndDarkHexValues() {
    struct ExpectedPalette {
        let preset: BroPreset
        let accent: (light: UInt32, dark: UInt32)
        let onAccent: (light: UInt32, dark: UInt32)
        let heroSurface: (light: UInt32, dark: UInt32)
        let heroHighlight: (light: UInt32, dark: UInt32)
        let paper: (light: UInt32, dark: UInt32)
        let card: (light: UInt32, dark: UInt32)
    }

    let expected: [ExpectedPalette] = [
        ExpectedPalette(
            preset: .evergreen,
            accent: (0x126451, 0x98DFB9),
            onAccent: (0xFFFFFF, 0x083026),
            heroSurface: (0x104F42, 0x153F36),
            heroHighlight: (0xC2EF93, 0xC2EF93),
            paper: (0xF5F6F2, 0x101816),
            card: (0xFFFFFF, 0x1B2723)
        ),
        ExpectedPalette(
            preset: .ocean,
            accent: (0x0E7490, 0x22D3EE),
            onAccent: (0xFFFFFF, 0x0B1120),
            heroSurface: (0x0E4F66, 0x0B3647),
            heroHighlight: (0x67E8F9, 0x67E8F9),
            paper: (0xF4F7FA, 0x0B1120),
            card: (0xFFFFFF, 0x111A2E)
        ),
        ExpectedPalette(
            preset: .indigo,
            accent: (0x4338CA, 0xA5B4FC),
            onAccent: (0xFFFFFF, 0x141238),
            heroSurface: (0x2B256B, 0x201B52),
            heroHighlight: (0xC7D2FE, 0xC7D2FE),
            paper: (0xF4F5FA, 0x0F101A),
            card: (0xFFFFFF, 0x1A1C2C)
        ),
        ExpectedPalette(
            preset: .ember,
            accent: (0xB34712, 0xFFB07A),
            onAccent: (0xFFFFFF, 0x451A08),
            heroSurface: (0x7A3114, 0x592512),
            heroHighlight: (0xFFD38A, 0xFFD38A),
            paper: (0xF8F5F2, 0x191310),
            card: (0xFFFFFF, 0x261D19)
        ),
        ExpectedPalette(
            preset: .rose,
            accent: (0xA82452, 0xFF9EBC),
            onAccent: (0xFFFFFF, 0x450D21),
            heroSurface: (0x731B3D, 0x541730),
            heroHighlight: (0xFFC2D9, 0xFFC2D9),
            paper: (0xF9F3F5, 0x1A1115),
            card: (0xFFFFFF, 0x281B21)
        ),
        ExpectedPalette(
            preset: .graphite,
            accent: (0x374151, 0xCBD5E1),
            onAccent: (0xFFFFFF, 0x141A21),
            heroSurface: (0x272E38, 0x1F252E),
            heroHighlight: (0xB8ECD7, 0xB8ECD7),
            paper: (0xF4F5F6, 0x111316),
            card: (0xFFFFFF, 0x1C1F24)
        )
    ]

    #expect(expected.map(\.preset) == BroPreset.allCases)

    for entry in expected {
        let palette = entry.preset.palette
        expectColor(palette.accent, matchesLight: entry.accent.light, dark: entry.accent.dark)
        expectColor(palette.onAccent, matchesLight: entry.onAccent.light, dark: entry.onAccent.dark)
        expectColor(palette.heroSurface, matchesLight: entry.heroSurface.light, dark: entry.heroSurface.dark)
        expectColor(palette.heroHighlight, matchesLight: entry.heroHighlight.light, dark: entry.heroHighlight.dark)
        expectColor(palette.paper, matchesLight: entry.paper.light, dark: entry.paper.dark)
        expectColor(palette.card, matchesLight: entry.card.light, dark: entry.card.dark)
    }
}

@Test @MainActor func themeColorTokensReactToAppearanceStoreShared() {
    let sharedAppearance = AppearanceStore.shared
    let sharedDebug = StyleDebugStore.shared
    let originalMode = sharedAppearance.mode
    let originalPreset = sharedAppearance.preset
    let originalOverlay = sharedDebug.showOverlay
    let originalDebugAccent = sharedDebug.accentPreset
    defer {
        sharedAppearance.mode = originalMode
        sharedAppearance.preset = originalPreset
        sharedDebug.showOverlay = originalOverlay
        sharedDebug.accentPreset = originalDebugAccent
    }

    sharedDebug.showOverlay = false
    sharedDebug.accentPreset = .evergreen

    sharedAppearance.preset = .indigo
    expectColor(BroColor.accent, matchesLight: 0x4338CA, dark: 0xA5B4FC)
    expectColor(BroColor.onAccent, matchesLight: 0xFFFFFF, dark: 0x141238)
    expectColor(BroColor.heroSurface, matchesLight: 0x2B256B, dark: 0x201B52)
    expectColor(BroColor.heroHighlight, matchesLight: 0xC7D2FE, dark: 0xC7D2FE)
    expectColor(BroColor.paper, matchesLight: 0xF4F5FA, dark: 0x0F101A)
    expectColor(BroColor.card, matchesLight: 0xFFFFFF, dark: 0x1A1C2C)

    sharedAppearance.preset = .rose
    expectColor(BroColor.accent, matchesLight: 0xA82452, dark: 0xFF9EBC)
    expectColor(BroColor.onAccent, matchesLight: 0xFFFFFF, dark: 0x450D21)
    expectColor(BroColor.heroSurface, matchesLight: 0x731B3D, dark: 0x541730)
    expectColor(BroColor.heroHighlight, matchesLight: 0xFFC2D9, dark: 0xFFC2D9)
    expectColor(BroColor.paper, matchesLight: 0xF9F3F5, dark: 0x1A1115)
    expectColor(BroColor.card, matchesLight: 0xFFFFFF, dark: 0x281B21)

    sharedAppearance.preset = .graphite
    expectColor(BroColor.accent, matchesLight: 0x374151, dark: 0xCBD5E1)
    expectColor(BroColor.onAccent, matchesLight: 0xFFFFFF, dark: 0x141A21)
    expectColor(BroColor.heroSurface, matchesLight: 0x272E38, dark: 0x1F252E)
    expectColor(BroColor.heroHighlight, matchesLight: 0xB8ECD7, dark: 0xB8ECD7)
    expectColor(BroColor.paper, matchesLight: 0xF4F5F6, dark: 0x111316)
    expectColor(BroColor.card, matchesLight: 0xFFFFFF, dark: 0x1C1F24)
}

@Test @MainActor func broColorReactsLiveToPresetAndStyleDebugOverrides() {
    let sharedAppearance = AppearanceStore.shared
    let sharedDebug = StyleDebugStore.shared
    let originalMode = sharedAppearance.mode
    let originalPreset = sharedAppearance.preset
    let originalOverlay = sharedDebug.showOverlay
    let originalDebugAccent = sharedDebug.accentPreset
    defer {
        sharedAppearance.mode = originalMode
        sharedAppearance.preset = originalPreset
        sharedDebug.showOverlay = originalOverlay
        sharedDebug.accentPreset = originalDebugAccent
    }

    sharedDebug.showOverlay = false
    sharedDebug.accentPreset = .evergreen

    // Switch to Ocean (WCAG AA darkened Light accent #0E7490, Dark #22D3EE)
    sharedAppearance.preset = .ocean
    expectColor(BroColor.accent, matchesLight: 0x0E7490, dark: 0x22D3EE)
    expectColor(BroColor.paper, matchesLight: 0xF4F7FA, dark: 0x0B1120)
    expectColor(BroColor.card, matchesLight: 0xFFFFFF, dark: 0x111A2E)

    // Switch to Indigo (#4338CA / #A5B4FC)
    sharedAppearance.preset = .indigo
    expectColor(BroColor.accent, matchesLight: 0x4338CA, dark: 0xA5B4FC)
    expectColor(BroColor.paper, matchesLight: 0xF4F5FA, dark: 0x0F101A)
    expectColor(BroColor.card, matchesLight: 0xFFFFFF, dark: 0x1A1C2C)

    // Live StyleDebugStore accent override takes effect immediately while overlay is on
    sharedDebug.showOverlay = true
    sharedDebug.accentPreset = .orange
    #expect(resolvedRGBA(BroColor.accent, style: .light) == resolvedRGBA(.orange, style: .light))
    expectColor(BroColor.paper, matchesLight: 0xF4F5FA, dark: 0x0F101A)
    expectColor(BroColor.card, matchesLight: 0xFFFFFF, dark: 0x1A1C2C)

    // Turning overlay off restores active preset accent immediately
    sharedDebug.showOverlay = false
    expectColor(BroColor.accent, matchesLight: 0x4338CA, dark: 0xA5B4FC)

    // Re-enabling overlay and selecting a new preset clears override and updates all slots
    sharedDebug.showOverlay = true
    sharedDebug.accentPreset = .rose
    sharedAppearance.selectPreset(.ember, styleDebug: sharedDebug)
    expectColor(BroColor.accent, matchesLight: 0xB34712, dark: 0xFFB07A)
    expectColor(BroColor.paper, matchesLight: 0xF8F5F2, dark: 0x191310)
    expectColor(BroColor.card, matchesLight: 0xFFFFFF, dark: 0x261D19)

    // Isolated store instances must not mutate BroActivePalette.shared
    let (defaults, suite) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let isolatedAppearance = AppearanceStore(defaults: defaults)
    isolatedAppearance.preset = .graphite
    #expect(BroActivePalette.shared.preset == .ember)
    expectColor(BroColor.accent, matchesLight: 0xB34712, dark: 0xFFB07A)
}

@Test @MainActor func broDesignSemanticStatusTokensThemeAndButtonVariants() {
    expectColor(BroColor.statusPositive, matchesLight: 0x166534, dark: 0x4ADE80)
    expectColor(BroColor.statusWarning, matchesLight: 0x92400E, dark: 0xFBBF24)
    expectColor(BroColor.statusNegative, matchesLight: 0xB91C1C, dark: 0xFCA5A5)
    expectColor(BroColor.statusNeutral, matchesLight: 0x4B5563, dark: 0xCBD5E1)
    expectColor(BroColor.onNegative, matchesLight: 0xFFFFFF, dark: 0x111316)
    expectColor(BroColor.heroNegative, matchesLight: 0xFCA5A5, dark: 0xFCA5A5)
    expectColor(BroColor.chartReserved, matchesLight: 0x4F46E5, dark: 0x818CF8)
    #expect(BroColor.chartSeries.count == 10)

    for preset in BroPreset.allCases {
        let palette = preset.palette
        for style in [UIUserInterfaceStyle.light, .dark] {
            let heroBg = resolvedRGBA(palette.heroSurface, style: style)
            let heroNeg = resolvedRGBA(BroColor.heroNegative, style: style)
            let ratio = wcagContrast(heroNeg, heroBg)
            #expect(ratio >= 4.5, "heroNegative WCAG AA failed on \(preset.rawValue) \(style): \(ratio)")
        }
    }

    for preset in BroPreset.allCases {
        let theme = BroTheme.from(palette: preset.palette)
        #expect(theme.accent == preset.palette.accent)
        #expect(theme.positive == preset.palette.accent)
        #expect(theme.onAccent == preset.palette.onAccent)
        #expect(theme.surface == preset.palette.card)
        #expect(theme.negative == BroColor.statusNegative)
        #expect(theme.onNegative == BroColor.onNegative)
    }

    #expect(BroButtonStyle.Variant.allCases == [.primary, .destructive, .outline, .secondary, .ghost])
    #expect(BroLayoutMetrics.outerCardPadding == 12)
    #expect(BroLayoutMetrics.headerHorizontalInset == 6)
    #expect(BroLayoutMetrics.minimumHitSize == 44)
    #expect(BroOpacity.glassTint == 0.92)
    #expect(BroTheme.glassTintOpacity == 0.92)
    #expect(BroRadius.card == 24)
    #expect(BroRadius.tile == 14)
    #expect(BroRadius.inner == 12)
    #expect(BroRadius.subTile == 10)
    #expect(BroRadius.sm == 8)
    #expect(BroRadius.compact == 6)
    let tintedAccent = resolvedRGBA(BroColor.glassTint(BroPreset.evergreen.accentColor), style: .light)
    #expect(abs(tintedAccent.a - 0.92) <= 0.005)

    #expect(BroListDensity.allCases == [.roomy, .compact])
    #expect(BroListDensity.roomy.iconSize == 40)
    #expect(BroListDensity.roomy.iconToTextGap == 12)
    #expect(BroListDensity.roomy.verticalPadding == 13)
    #expect(BroListDensity.roomy.horizontalPadding == 16)
    #expect(BroListDensity.roomy.dividerInset == 68)
    #expect(BroListDensity.compact.iconSize == 36)
    #expect(BroListDensity.compact.iconToTextGap == 11)
    #expect(BroListDensity.compact.verticalPadding == 11)
    #expect(BroListDensity.compact.horizontalPadding == 14)
    #expect(BroListDensity.compact.dividerInset == 61)
}

private func srgbLuminance(_ rgba: RGBA) -> Double {
    func lin(_ c: CGFloat) -> Double {
        let v = Double(c)
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin(rgba.r) + 0.7152 * lin(rgba.g) + 0.0722 * lin(rgba.b)
}

private func wcagContrast(_ a: RGBA, _ b: RGBA) -> Double {
    let l1 = srgbLuminance(a)
    let l2 = srgbLuminance(b)
    return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
}

private func alphaComposite(_ fg: RGBA, alpha: CGFloat, over bg: RGBA) -> RGBA {
    RGBA(
        r: fg.r * alpha + bg.r * (1 - alpha),
        g: fg.g * alpha + bg.g * (1 - alpha),
        b: fg.b * alpha + bg.b * (1 - alpha),
        a: 1
    )
}

@Test @MainActor func broStatusPillForegroundMeetsWCAGAAAcrossAllPresetsAndTints() {
    let schemes: [(ColorScheme, UIUserInterfaceStyle, CGFloat)] = [
        (.light, .light, CGFloat(BroOpacity.statusPillLight)),
        (.dark, .dark, CGFloat(BroOpacity.statusPillDark))
    ]

    for preset in BroPreset.allCases {
        let palette = preset.palette
        let tints: [Color] = [
            palette.accent,
            BroColor.statusPositive,
            BroColor.statusWarning,
            BroColor.statusNegative,
            BroColor.statusNeutral,
            .teal,
            .red,
            .secondary
        ]

        for (scheme, uiStyle, pillAlpha) in schemes {
            let paper = resolvedRGBA(palette.paper, style: uiStyle)
            let card = resolvedRGBA(palette.card, style: uiStyle)

            for tint in tints {
                let rawTint = resolvedRGBA(tint, style: uiStyle)
                let tintOnPaper = alphaComposite(rawTint, alpha: rawTint.a, over: paper)
                let tintOnCard = alphaComposite(rawTint, alpha: rawTint.a, over: card)
                let fillOnPaper = alphaComposite(tintOnPaper, alpha: pillAlpha, over: paper)
                let fillOnCard = alphaComposite(tintOnCard, alpha: pillAlpha, over: card)

                let fgColor = BroColor.statusPillForeground(for: tint, colorScheme: scheme, palette: palette)
                let rawFg = resolvedRGBA(fgColor, style: uiStyle)
                let fgOnPaper = alphaComposite(rawFg, alpha: rawFg.a, over: fillOnPaper)
                let fgOnCard = alphaComposite(rawFg, alpha: rawFg.a, over: fillOnCard)

                let ratioPaper = wcagContrast(fgOnPaper, fillOnPaper)
                let ratioCard = wcagContrast(fgOnCard, fillOnCard)
                #expect(ratioPaper >= 4.5, "WCAG AA failed on paper for \(preset.rawValue) \(scheme): \(ratioPaper)")
                #expect(ratioCard >= 4.5, "WCAG AA failed on card for \(preset.rawValue) \(scheme): \(ratioCard)")
            }
        }
    }
}

@Test @MainActor func appearanceCoordinatesCleanlyWithStyleDebugStore() {
    let (appearanceDefaults, appearanceSuite) = makeIsolatedDefaults()
    let (debugDefaults, debugSuite) = makeIsolatedDefaults()
    defer {
        appearanceDefaults.removePersistentDomain(forName: appearanceSuite)
        debugDefaults.removePersistentDomain(forName: debugSuite)
    }

    let appearance = AppearanceStore(defaults: appearanceDefaults)
    let styleDebug = StyleDebugStore(defaults: debugDefaults)

    appearance.preset = .ocean
    styleDebug.accentPreset = .orange
    styleDebug.showOverlay = false

    // When overlay is off, AppearanceStore is authoritative even if StyleDebugStore had a custom accent.
    #expect(resolvedRGBA(appearance.resolvedAccent(styleDebug: styleDebug), style: .light)
            == resolvedRGBA(ThemePreset.ocean.accentColor, style: .light))
    let themeOff = BroTheme.finance(appearance: appearance, styleDebug: styleDebug)
    #expect(themeOff.accent.map { resolvedRGBA($0, style: .light) }
            == resolvedRGBA(ThemePreset.ocean.accentColor, style: .light))
    #expect(themeOff.surface == ThemePreset.ocean.cardColor)

    // When overlay is on with a non-default accent, StyleDebugStore overrides accent temporarily.
    styleDebug.showOverlay = true
    #expect(appearance.resolvedAccent(styleDebug: styleDebug) == Color.orange)
    let themeOn = BroTheme.finance(appearance: appearance, styleDebug: styleDebug)
    #expect(themeOn.accent == Color.orange)
    #expect(themeOn.surface == ThemePreset.ocean.cardColor)

    // Selecting a preset in AppearanceView clears lingering StyleDebugStore accent override.
    appearance.selectPreset(.ember, styleDebug: styleDebug)
    #expect(appearance.preset == .ember)
    #expect(styleDebug.accentPreset == .evergreen)
    #expect(resolvedRGBA(appearance.resolvedAccent(styleDebug: styleDebug), style: .light)
            == resolvedRGBA(ThemePreset.ember.accentColor, style: .light))

    // Resetting StyleDebugStore defaults does not break AppearanceStore's chosen preset.
    styleDebug.accentPreset = .indigo
    styleDebug.resetDefaults()
    #expect(appearance.preset == .ember)
    #expect(resolvedRGBA(appearance.resolvedAccent(styleDebug: styleDebug), style: .light)
            == resolvedRGBA(ThemePreset.ember.accentColor, style: .light))
}

@Test @MainActor func appearanceStoreResetDefaultsClearsPersistence() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = AppearanceStore(defaults: defaults)
    store.mode = .light
    store.preset = .graphite

    store.resetDefaults()
    #expect(store.mode == .system)
    #expect(store.preset == .evergreen)
    for key in AppearanceStore.StorageKey.allCases {
        #expect(defaults.object(forKey: key.rawValue) == nil)
    }

    let reloaded = AppearanceStore(defaults: defaults)
    #expect(reloaded.mode == .system)
    #expect(reloaded.preset == .evergreen)
}

@Test func appVersionInfoFormatsMockAndBundleInfo() {
    #expect(
        AppVersionInfo.formattedFooter(infoDictionary: [
            "CFBundleShortVersionString": "0.2.0",
            "CFBundleVersion": "12"
        ]) == "bro-finance v0.2.0 (build 12)"
    )
    #expect(
        AppVersionInfo.formattedFooter(infoDictionary: [
            "CFBundleShortVersionString": "0.1.5",
            "CFBundleVersion": NSNumber(value: 6)
        ]) == "bro-finance v0.1.5 (build 6)"
    )
    #expect(
        AppVersionInfo.formattedFooter(infoDictionary: [
            "CFBundleShortVersionString": "0.1.5"
        ]) == "bro-finance v0.1.5"
    )
    #expect(
        AppVersionInfo.formattedFooter(infoDictionary: nil) == "bro-finance v0.0"
    )

    let liveFooter = AppVersionInfo.formattedFooter()
    #expect(liveFooter.hasPrefix("bro-finance v"))
    #expect(liveFooter.contains("(build "))
}
