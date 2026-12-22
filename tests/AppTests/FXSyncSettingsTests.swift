import Foundation
import Testing
@testable import BroFinance

@Suite("V6 — FXSyncSettings & AutoBackupSettings test isolation and schedule")
struct FXSyncSettingsTests {
    @Test("FXSyncSettings defaults to Off, respects intervals & suppresses auto-sync in tests")
    @MainActor
    func settingsDefaultOffAndRespectsSchedule() {
        let suiteName = "fx-settings-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = FXSyncSettings(defaults: defaults)
        #expect(settings.frequency == .off)
        #expect(!settings.isDue(now: .now, isRunningTests: false))

        settings.frequency = .daily
        #expect(settings.isDue(now: .now, isRunningTests: false))
        #expect(!settings.isDue(now: .now, isRunningTests: true))

        let t0 = Date(timeIntervalSince1970: 1_766_000_000)
        settings.lastSyncedAt = t0
        #expect(!settings.isDue(now: t0.addingTimeInterval(3600), isRunningTests: false))
        #expect(settings.isDue(now: t0.addingTimeInterval(24 * 3600 + 1), isRunningTests: false))

        settings.frequency = .weekly
        #expect(!settings.isDue(now: t0.addingTimeInterval(3 * 24 * 3600), isRunningTests: false))
        #expect(settings.isDue(now: t0.addingTimeInterval(7 * 24 * 3600 + 1), isRunningTests: false))
    }

    @Test("Non-UUID BRO_FINANCE_TEST_LEDGER produces deterministic paths across repeated calls")
    @MainActor
    func nonUUIDTestLedgerProducesStableSanitizedID() {
        let env = ["BRO_FINANCE_TEST_LEDGER": "temporary"]
        let id1 = AppSessionRegistry.sanitizedTestRunID(environment: env)
        let id2 = AppSessionRegistry.sanitizedTestRunID(environment: env)
        #expect(id1 == "temporary")
        #expect(id1 == id2)

        let uuidStr = UUID().uuidString
        #expect(AppSessionRegistry.sanitizedTestRunID(environment: ["BRO_FINANCE_TEST_LEDGER": uuidStr]) == uuidStr)
    }
}
