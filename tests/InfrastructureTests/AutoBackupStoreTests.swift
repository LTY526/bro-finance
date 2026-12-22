import Application
import Domain
import Foundation
import Infrastructure
import Testing

private final class InMemoryBackupStore: PurchaseStore {
    var ledger: Ledger
    init(_ ledger: Ledger) { self.ledger = ledger }
    func load() throws -> Ledger { ledger }
    func save(_ ledger: Ledger) throws { self.ledger = ledger }
}

@Suite("V6-T05 — Change-aware auto-backups, deterministic SHA-256 dedup, safety ring & pre-v3 restore")
struct AutoBackupStoreTests {
    private static func withTempDir(_ body: (URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("autobackup-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir)
    }

    @Test("Deterministic SHA-256 deduplicates unchanged ledgers and ignores FX-only exchangeRateHistory refreshes")
    func sha256DedupIgnoresFXOnlyHistoryChanges() throws {
        try Self.withTempDir { dir in
            let privateDir = dir.appendingPathComponent("AutoBackups", isDirectory: true)
            let store = AutoBackupStore(directoryURL: privateDir)
            let bank = Account(name: "MYR", kind: .bank, openingBalance: 10_000, currencyCode: "MYR")
            let base = Ledger(accounts: [bank], currencyCode: "MYR")
            let t1 = Date(timeIntervalSince1970: 1_766_000_000)
            let t2 = t1.addingTimeInterval(86_400)

            let first = try store.createScheduledSnapshotIfChanged(ledger: base, retentionCount: 7, now: t1)
            #expect(first != nil)

            // Same ledger again -> deduplicated (nil).
            let second = try store.createScheduledSnapshotIfChanged(ledger: base, retentionCount: 7, now: t2)
            #expect(second == nil)
            #expect(store.listSnapshots().count == 1)

            // FX-only sync (updating BOTH exchangeRateHistory AND unpinned exchangeRates via applyFXSyncSnapshot)
            // -> still deduplicated so daily Frankfurter sync never burns backup slots (V6-D02).
            let memStore = InMemoryBackupStore(base)
            let session = try LedgerSession(store: memStore)
            try session.applyFXSyncSnapshot(ExchangeRateSnapshot(
                day: "2026-12-22",
                unitsPerUSD: ["USD": 1.0, "MYR": 4.20, "SGD": 1.30, "EUR": 0.92],
                source: .auto
            ))
            let third = try store.createScheduledSnapshotIfChanged(ledger: session.ledger, retentionCount: 7, now: t2.addingTimeInterval(86_400))
            #expect(third == nil)
            #expect(store.listSnapshots().count == 1)

            // User-authored purchase added -> writes new snapshot.
            let meal = Purchase(title: "Lunch", category: "Food", accountID: bank.id, total: 1_200, date: t2)
            let mutated = Ledger(accounts: [bank], purchases: [meal], currencyCode: "MYR")
            let fourth = try store.createScheduledSnapshotIfChanged(ledger: mutated, retentionCount: 7, now: t2.addingTimeInterval(172_800))
            #expect(fourth != nil)
            #expect(store.listSnapshots().count == 2)
        }
    }

    @Test("Retention prunes regular snapshots while keeping separate safety ring and syncing Files mirror")
    func retentionSafetyRingAndFilesMirrorResilience() throws {
        try Self.withTempDir { dir in
            let privateDir = dir.appendingPathComponent("AutoBackups", isDirectory: true)
            let mirrorDir = dir.appendingPathComponent("FilesMirror", isDirectory: true)
            let store = AutoBackupStore(directoryURL: privateDir, mirrorDirectoryURL: mirrorDir)
            let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000, currencyCode: "USD")
            let baseTime = Date(timeIntervalSince1970: 1_766_000_000)

            // Create 1 safety snapshot + 4 manual snapshots with retention = 2.
            _ = try store.createSnapshot(
                trigger: .beforeClear,
                ledger: Ledger(accounts: [bank], currencyCode: "USD"),
                retentionCount: 2,
                mirrorToFiles: true,
                now: baseTime
            )
            for i in 1...4 {
                let p = Purchase(title: "Item \(i)", category: "Food", accountID: bank.id, total: Int64(i * 100), date: baseTime)
                _ = try store.createSnapshot(
                    trigger: .manual,
                    ledger: Ledger(accounts: [bank], purchases: [p], currencyCode: "USD"),
                    retentionCount: 2,
                    mirrorToFiles: true,
                    now: baseTime.addingTimeInterval(Double(i * 60))
                )
            }

            let listed = store.listSnapshots()
            #expect(listed.filter { !$0.trigger.isSafety }.count == 2)
            #expect(listed.filter { $0.trigger == .beforeClear }.count == 1)

            // Mirror directory has exact same 3 files.
            let mirrorFiles = try FileManager.default.contentsOfDirectory(atPath: mirrorDir.path)
            #expect(mirrorFiles.count == 3)

            // Deleting the Files mirror externally never breaks private restore!
            try FileManager.default.removeItem(at: mirrorDir)
            let restored = try store.loadLedger(for: listed[0])
            #expect(restored.purchases.count == 1)
        }
    }

    @Test("Locked device fails closed on safety snapshot, and permanent pre-v3 raw Document restores in-app")
    func failClosedWhenLockedAndPreV3RawDocumentRestores() throws {
        try Self.withTempDir { dir in
            let lockedStore = AutoBackupStore(
                directoryURL: dir.appendingPathComponent("Locked", isDirectory: true),
                canAccessProtectedData: { false }
            )
            #expect(throws: AutoBackupError.protectedDataUnavailable) {
                try lockedStore.createSnapshot(trigger: .beforeReset, ledger: Ledger())
            }

            // End-to-end v2 -> v3 upgrade creates ledger.pre-v3.json which AutoBackupStore surfaces pinned & restorable.
            let ledgerURL = dir.appendingPathComponent("ledger.json")
            let sgdAcc = Account(name: "SGD", kind: .bank, openingBalance: 5_000, currencyCode: "SGD")
            let v2Ledger = Ledger(accounts: [sgdAcc], currencyCode: "MYR", exchangeRates: ["SGD": 3.30])
            struct V2Doc: Encodable { let version: Int; let ledger: Ledger }
            try JSONEncoder().encode(V2Doc(version: 2, ledger: v2Ledger)).write(to: ledgerURL)

            let fileStore = LocalPurchaseStore(url: ledgerURL)
            let session = try LedgerSession(store: fileStore)
            try session.savePurchase(Purchase(title: "Coffee", category: "Food", accountID: sgdAcc.id, total: 500, date: .now))

            let backupStore = AutoBackupStore(
                directoryURL: dir.appendingPathComponent("AutoBackups", isDirectory: true),
                preV3BackupURL: fileStore.preV3BackupURL
            )
            let snapshots = backupStore.listSnapshots()
            let migrationSnap = try #require(snapshots.first(where: { $0.trigger == .beforeMigration }))
            #expect(migrationSnap.pinned)
            #expect(migrationSnap.format == .rawDocument)

            // deleteAllSnapshots(includePinnedMigration: false) preserves the permanent pre-v3 copy.
            try backupStore.deleteAllSnapshots(includePinnedMigration: false)
            #expect(backupStore.listSnapshots().contains(where: { $0.trigger == .beforeMigration }))

            let restoredV2 = try backupStore.loadLedger(for: migrationSnap)
            #expect(restoredV2.purchases.isEmpty)
            #expect(restoredV2.pinnedExchangeRateCurrencies == ["SGD"])
        }
    }
}
