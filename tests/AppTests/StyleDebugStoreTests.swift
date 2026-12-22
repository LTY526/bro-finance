import Foundation
import SwiftUI
import Testing
@testable import BroFinance

private func makeIsolatedDefaults() -> (UserDefaults, String) {
    let suiteName = "bro-finance.styleDebugTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
}

@Test @MainActor func styleDebugStoreDefaults() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = StyleDebugStore(defaults: defaults)
    #expect(store.showOverlay == false)
    #expect(store.isPanelOpen == false)
    #expect(store.fieldLabelSize == 14.5)
    #expect(store.fieldValueSize == 14.5)
    #expect(store.amountValueSize == 17.5)
    #expect(store.formRowHeight == 44)
    #expect(store.trayHeight == 295)
    #expect(store.trayBottomPadding == 20)
    #expect(store.keyboardBarGap == 10)
    #expect(store.cardCornerRadius == 24)
    #expect(store.accentPreset == .evergreen)
    #expect(store.transactionUIStyle == .current)
}

@Test @MainActor func styleDebugStorePersistsAcrossInstances() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let first = StyleDebugStore(defaults: defaults)
    first.showOverlay = true
    first.isPanelOpen = true
    first.fieldLabelSize = 14
    first.fieldValueSize = 16.5
    first.amountValueSize = 22
    first.formRowHeight = 50
    first.trayHeight = 320
    first.trayBottomPadding = 0
    first.keyboardBarGap = 0
    first.cardCornerRadius = 18
    first.accentPreset = .indigo
    first.transactionUIStyle = .nativeProto

    let reloaded = StyleDebugStore(defaults: defaults)
    #expect(reloaded.showOverlay)
    #expect(reloaded.isPanelOpen == false)
    #expect(reloaded.fieldLabelSize == 14)
    #expect(reloaded.fieldValueSize == 16.5)
    #expect(reloaded.amountValueSize == 22)
    #expect(reloaded.formRowHeight == 50)
    #expect(reloaded.trayHeight == 320)
    #expect(reloaded.trayBottomPadding == 0)
    #expect(reloaded.keyboardBarGap == 0)
    #expect(reloaded.cardCornerRadius == 18)
    #expect(reloaded.accentPreset == .indigo)
    #expect(reloaded.transactionUIStyle == .nativeProto)
}

@Test @MainActor func hidingStyleDebugOverlayClosesPanelAndPersists() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = StyleDebugStore(defaults: defaults)
    store.showOverlay = true
    store.isPanelOpen = true
    store.showOverlay = false

    #expect(store.isPanelOpen == false)
    #expect(StyleDebugStore(defaults: defaults).showOverlay == false)
}

@Test @MainActor func styleDebugStoreClampsOutOfRangeValues() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = StyleDebugStore(defaults: defaults)
    store.fieldLabelSize = 5
    store.fieldValueSize = 99
    store.amountValueSize = 1
    store.formRowHeight = 100
    store.trayHeight = 50
    store.trayBottomPadding = -10
    store.keyboardBarGap = 99
    store.cardCornerRadius = 2

    #expect(store.fieldLabelSize == 12)
    #expect(store.fieldValueSize == 22)
    #expect(store.amountValueSize == 14)
    #expect(store.formRowHeight == 58)
    #expect(store.trayHeight == 230)
    #expect(store.trayBottomPadding == 0)
    #expect(store.keyboardBarGap == 28)
    #expect(store.cardCornerRadius == 12)
}

@Test @MainActor func styleDebugStoreResetDefaultsClearsPersistence() {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = StyleDebugStore(defaults: defaults)
    store.showOverlay = true
    store.isPanelOpen = true
    store.fieldLabelSize = 18
    store.fieldValueSize = 19
    store.amountValueSize = 24
    store.formRowHeight = 52
    store.trayHeight = 340
    store.trayBottomPadding = 32
    store.keyboardBarGap = 20
    store.cardCornerRadius = 16
    store.accentPreset = .rose
    store.transactionUIStyle = .nativeProto

    store.resetDefaults()

    #expect(store.showOverlay)
    #expect(store.isPanelOpen)
    #expect(store.fieldLabelSize == 14.5)
    #expect(store.fieldValueSize == 14.5)
    #expect(store.amountValueSize == 17.5)
    #expect(store.formRowHeight == 44)
    #expect(store.trayHeight == 295)
    #expect(store.trayBottomPadding == 20)
    #expect(store.keyboardBarGap == 10)
    #expect(store.cardCornerRadius == 24)
    #expect(store.accentPreset == .evergreen)
    #expect(store.transactionUIStyle == .current)

    for key in StyleDebugStore.StorageKey.allCases {
        #expect(defaults.object(forKey: key.rawValue) == nil)
    }

    let fresh = StyleDebugStore(defaults: defaults)
    #expect(fresh.showOverlay)
    #expect(fresh.snapshot == store.snapshot)
}

@Test @MainActor func styleDebugStoreExportedJSONRoundTrip() throws {
    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = StyleDebugStore(defaults: defaults)
    store.fieldLabelSize = 14.5
    store.fieldValueSize = 15.5
    store.amountValueSize = 21
    store.formRowHeight = 46
    store.trayHeight = 305
    store.trayBottomPadding = 16
    store.keyboardBarGap = 12
    store.cardCornerRadius = 20
    store.accentPreset = .teal
    store.transactionUIStyle = .nativeProto

    let json = store.exportedJSON
    #expect(json.contains("\n"))
    #expect(json.contains("\"accentPreset\" : \"teal\""))
    #expect(json.contains("\"transactionUIStyle\" : \"nativeProto\""))

    let data = try #require(json.data(using: .utf8))
    let decoded = try JSONDecoder().decode(StyleDebugStore.Snapshot.self, from: data)
    #expect(decoded == StyleDebugStore.Snapshot(
        fieldLabelSize: 14.5,
        fieldValueSize: 15.5,
        amountValueSize: 21,
        formRowHeight: 46,
        trayHeight: 305,
        trayBottomPadding: 16,
        keyboardBarGap: 12,
        cardCornerRadius: 20,
        accentPreset: "teal",
        transactionUIStyle: "nativeProto"
    ))
    #expect(decoded == store.snapshot)
}

@Test @MainActor func styleDebugAccentPresetsAndThemeIntegration() {
    let allRawValues = StyleDebugStore.AccentPreset.allCases.map(\.rawValue)
    #expect(allRawValues == ["evergreen", "emerald", "teal", "blue", "indigo", "orange", "rose"])

    for preset in StyleDebugStore.AccentPreset.allCases {
        #expect(preset.id == preset.rawValue)
        #expect(!preset.displayName.isEmpty)
        _ = preset.color
        _ = preset.onAccentColor
    }
    #expect(StyleDebugStore.AccentPreset.evergreen.color == Color("AccentColor"))

    let (defaults, suiteName) = makeIsolatedDefaults()
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let store = StyleDebugStore(defaults: defaults)
    store.accentPreset = .orange
    store.cardCornerRadius = 18

    let theme = RegistryTheme.finance(using: store)
    #expect(theme.accent == Color.orange)
    #expect(theme.positive == Color.orange)
    #expect(theme.metrics.cardRadius == 18)
}

@Test func styleDebugStoreEnabledFollowsTestLedgerEnvironment() {
    #expect(StyleDebugStore.isEnabled(environment: [:]) == true)
    #expect(StyleDebugStore.isEnabled(environment: ["OTHER": "1"]) == true)
    #expect(StyleDebugStore.isEnabled(environment: ["BRO_FINANCE_TEST_LEDGER": "temporary"]) == false)
    #expect(StyleDebugStore.isEnabled(environment: ["BRO_FINANCE_TEST_LEDGER": ""]) == false)
}
