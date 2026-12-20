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

@Test @MainActor func appearanceStoreDefaultsPreserveV015Baseline() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = AppearanceStore(defaults: defaults)
    #expect(store.mode == .system)
    #expect(store.mode.colorScheme == nil)
    #expect(store.preset == .evergreen)
    #expect(store.isIsolated == false)
    #expect(store.accentColor == Color("AccentColor"))
    #expect(store.heroSurfaceColor == Color("Evergreen"))
    #expect(store.heroHighlightColor == Color("Lime"))
    #expect(store.paperColor == Color("Paper"))
    #expect(store.cardColor == Color("Card"))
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
    #expect(Color.financePaper == ThemePreset.indigo.paperColor)
    #expect(Color.financeCard == ThemePreset.indigo.cardColor)
    #expect(resolvedRGBA(Color.financeAccent, style: .light) == resolvedRGBA(ThemePreset.indigo.accentColor, style: .light))
    #expect(resolvedRGBA(Color.financeHeroSurface, style: .dark) == resolvedRGBA(ThemePreset.indigo.heroSurfaceColor, style: .dark))
    #expect(resolvedRGBA(Color.financeHeroHighlight, style: .light) == resolvedRGBA(ThemePreset.indigo.heroHighlightColor, style: .light))
    #expect(resolvedRGBA(Color.financePaper, style: .dark) == resolvedRGBA(ThemePreset.indigo.paperColor, style: .dark))
    #expect(resolvedRGBA(Color.financeCard, style: .dark) == resolvedRGBA(ThemePreset.indigo.cardColor, style: .dark))

    sharedAppearance.preset = .rose
    #expect(resolvedRGBA(Color.financeAccent, style: .dark) == resolvedRGBA(ThemePreset.rose.accentColor, style: .dark))
    #expect(resolvedRGBA(Color.financeHeroSurface, style: .light) == resolvedRGBA(ThemePreset.rose.heroSurfaceColor, style: .light))
    #expect(resolvedRGBA(Color.financePaper, style: .dark) == resolvedRGBA(ThemePreset.rose.paperColor, style: .dark))
    #expect(resolvedRGBA(Color.financeCard, style: .dark) == resolvedRGBA(ThemePreset.rose.cardColor, style: .dark))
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
    let themeOff = RegistryTheme.finance(appearance: appearance, styleDebug: styleDebug)
    #expect(themeOff.accent.map { resolvedRGBA($0, style: .light) }
            == resolvedRGBA(ThemePreset.ocean.accentColor, style: .light))
    #expect(themeOff.surface == ThemePreset.ocean.cardColor)

    // When overlay is on with a non-default accent, StyleDebugStore overrides accent temporarily.
    styleDebug.showOverlay = true
    #expect(appearance.resolvedAccent(styleDebug: styleDebug) == Color.orange)
    let themeOn = RegistryTheme.finance(appearance: appearance, styleDebug: styleDebug)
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
