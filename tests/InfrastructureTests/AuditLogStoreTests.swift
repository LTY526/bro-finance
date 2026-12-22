import Application
import Domain
import Foundation
import Infrastructure
import Testing

private final class FailingAuditStore: AuditLogStoreProtocol {
    struct WriteError: Error {}
    var fileURL: URL? { nil }
    func append(_ entry: AuditEntry) throws { throw WriteError() }
    func readEntries(limit: Int?, entityID: UUID?) -> [AuditEntry] { [] }
    func snapshotBytes() -> Data? { nil }
    func rotateBackup(tag: String) throws -> URL? { nil }
    func reset(withInitialEntry entry: AuditEntry?) throws {}
}

@Suite("V6-T03 — Append-only audit log, resilience & ZIP backup integration")
struct AuditLogStoreTests {
    private static func withTempDir(_ body: (URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("audit-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir)
    }

    @Test("Append, newest-first read, entityID filter, redacted summary & corrupt-tail resilience")
    func appendReadFilterAndCorruptTailResilience() throws {
        try Self.withTempDir { dir in
            let logURL = dir.appendingPathComponent("audit-log.jsonl")
            let store = AuditLogStore(url: logURL)
            let pID = UUID()
            let aID = UUID()

            try store.append(AuditEntry(
                action: .accountCreated,
                entityKind: "account",
                entityID: aID,
                summary: "Created bank account Maybank (1000.00 MYR)",
                redactedSummary: "Created bank account Maybank",
                changedFields: ["name"]
            ))
            try store.append(AuditEntry(
                action: .purchaseCreated,
                entityKind: "purchase",
                entityID: pID,
                summary: "Created expense Lunch (12.50 MYR)",
                redactedSummary: "Created expense Lunch",
                changedFields: ["total"]
            ))

            // Simulate crash leaving a truncated corrupt trailing JSON line.
            let handle = try FileHandle(forWritingTo: logURL)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("{\"corrupt\": tru".utf8))
            try handle.close()

            let all = store.readEntries()
            #expect(all.count == 2)
            #expect(all[0].action == .purchaseCreated)
            #expect(all[0].displayedSummary(hideBalances: false) == "Created expense Lunch (12.50 MYR)")
            #expect(all[0].displayedSummary(hideBalances: true) == "Created expense Lunch")
            #expect(all[1].action == .accountCreated)

            let filtered = store.readEntries(entityID: pID)
            #expect(filtered.count == 1)
            #expect(filtered[0].entityID == pID)

            let limited = store.readEntries(limit: 1)
            #expect(limited.count == 1)
            #expect(limited[0].action == .purchaseCreated)
        }
    }

    @Test("LedgerSession logs mutations, skips no-ops, isolates audit failures & resets audit log cleanly on resetLedger")
    func ledgerSessionAuditAndFailureIsolation() throws {
        try Self.withTempDir { dir in
            let ledgerURL = dir.appendingPathComponent("ledger.json")
            let logURL = dir.appendingPathComponent("audit-log.jsonl")
            let audit = AuditLogStore(url: logURL)
            let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000, currencyCode: "MYR")
            let session = try LedgerSession(
                store: LocalPurchaseStore(url: ledgerURL),
                initial: Ledger(accounts: [bank], currencyCode: "MYR"),
                auditLog: audit
            )

            let meal = Purchase(title: "Nasi Lemak", category: "Food", accountID: bank.id, total: 1_200, date: .now)
            try session.savePurchase(meal)
            // Saving unchanged copy is a no-op and must not emit a duplicate audit entry.
            let persisted = session.ledger.purchases[0]
            try session.savePurchase(persisted)
            #expect(audit.readEntries().count == 1)
            #expect(audit.readEntries()[0].action == .purchaseCreated)

            var edited = persisted
            edited.total = 1_500
            try session.savePurchase(edited)
            #expect(audit.readEntries().count == 2)
            #expect(audit.readEntries()[0].action == .purchaseUpdated)
            #expect(audit.readEntries()[0].changedFields.contains("total"))

            // Reset clears active audit log with a single ledgerReset entry while rotating a .bak copy.
            try session.resetLedger(Ledger(accounts: [Account(name: "Cash", kind: .cash, currencyCode: "MYR")], currencyCode: "MYR"))
            let afterReset = audit.readEntries()
            #expect(afterReset.count == 1)
            #expect(afterReset[0].action == .ledgerReset)

            // Failing audit store never breaks ledger saves.
            let fragileSession = try LedgerSession(
                store: LocalPurchaseStore(url: dir.appendingPathComponent("fragile.json")),
                initial: Ledger(accounts: [bank], currencyCode: "MYR"),
                auditLog: FailingAuditStore()
            )
            try fragileSession.savePurchase(Purchase(title: "Safe", category: "Food", accountID: bank.id, total: 500, date: .now))
            #expect(fragileSession.ledger.purchases.count == 1)
        }
    }

    @Test("ZIP export bundles audit-log.jsonl and ZIP restore swaps it atomically")
    func zipExportAndRestoreAuditLogRoundTrip() throws {
        try Self.withTempDir { dir in
            let ledgerURL = dir.appendingPathComponent("ledger.json")
            let logURL = dir.appendingPathComponent("audit-log.jsonl")
            let receiptsDir = dir.appendingPathComponent("receipts", isDirectory: true)
            let zipURL = dir.appendingPathComponent("backup.zip")

            let audit = AuditLogStore(url: logURL)
            let bank = Account(name: "Bank", kind: .bank, openingBalance: 20_000, currencyCode: "USD")
            let session = try LedgerSession(
                store: LocalPurchaseStore(url: ledgerURL),
                initial: Ledger(accounts: [bank], currencyCode: "USD"),
                auditLog: audit
            )
            try session.savePurchase(Purchase(title: "Coffee", category: "Food", accountID: bank.id, total: 450, date: .now))
            #expect(audit.readEntries().count == 1)

            try LedgerBackup.exportZIP(
                session.ledger,
                receiptsRootDirectory: receiptsDir,
                to: zipURL,
                auditLogData: audit.snapshotBytes(),
                appVersion: "0.6.0"
            )

            // Mutate target session then restore from ZIP.
            let targetLedgerURL = dir.appendingPathComponent("target-ledger.json")
            let targetLogURL = dir.appendingPathComponent("target-audit-log.jsonl")
            let targetAudit = AuditLogStore(url: targetLogURL)
            let targetSession = try LedgerSession(
                store: LocalPurchaseStore(url: targetLedgerURL),
                initial: Ledger(accounts: [Account(name: "Cash", kind: .cash, currencyCode: "USD")], currencyCode: "USD"),
                auditLog: targetAudit
            )
            try targetAudit.append(AuditEntry(action: .settingsUpdated, entityKind: "settings", summary: "Pre-restore event"))

            let prepared = try LedgerBackup.prepareRestore(from: zipURL)
            try LedgerBackup.applyRestore(prepared, into: targetSession, receiptsRootDirectory: receiptsDir, auditLogStore: targetAudit)

            let restoredEntries = targetAudit.readEntries()
            #expect(restoredEntries.contains(where: { $0.action == .purchaseCreated }))
            #expect(restoredEntries.first?.action == .backupRestored)
        }
    }
}
