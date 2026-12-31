import Domain
import Foundation
import Observation

@Observable
public final class LedgerSession {
    private let store: any PurchaseStore
    public let auditLog: (any AuditLogStoreProtocol)?
    public private(set) var ledger: Ledger

    public init(
        store: any PurchaseStore,
        initial: Ledger = Ledger(),
        auditLog: (any AuditLogStoreProtocol)? = nil
    ) throws {
        self.store = store
        self.auditLog = auditLog
        let stored = try store.load()
        if stored == Ledger(), initial != stored {
            try initial.validate()
            try store.save(initial)
            ledger = initial
        } else {
            try stored.validate()
            ledger = stored
        }
    }

    public func setMonthStartDay(_ day: Int) throws {
        try commit(audit: { before, after, _ in
            AuditEntry(
                action: .settingsUpdated,
                entityKind: "settings",
                summary: "Month start day changed from \(before.monthStartDay) to \(after.monthStartDay)",
                changedFields: ["monthStartDay"]
            )
        }) { try $0.setMonthStartDay(day) }
    }

    func commit<Result>(
        audit: ((Ledger, Ledger, Result) -> AuditEntry?)? = nil,
        _ change: (inout Ledger) throws -> Result
    ) throws -> Result {
        let before = ledger
        var next = ledger
        let result = try change(&next)
        guard next != ledger else { return result }
        try replaceLedger(next)
        if let entry = audit?(before, next, result) {
            // Audit persistence is best-effort and never rolls back an already-committed ledger save.
            try? auditLog?.append(entry)
        }
        return result
    }

    public func clearTransactions() throws {
        try commit(audit: { before, _, _ in
            AuditEntry(
                action: .transactionsCleared,
                entityKind: "ledger",
                summary: "Cleared \(before.purchases.count) transactions, \(before.investmentValuations.count) valuations and \(before.balanceAdjustments.count) adjustments",
                changedFields: ["purchases", "investmentValuations", "balanceAdjustments"]
            )
        }) { $0.clearTransactions() }
    }

    public func replaceLedger(_ next: Ledger, auditEntry: AuditEntry? = nil) throws {
        try next.validate()
        try store.save(next)
        ledger = next
        if let auditEntry {
            try? auditLog?.append(auditEntry)
        }
    }

    public func resetLedger(_ fresh: Ledger) throws {
        try fresh.validate()
        _ = try? auditLog?.rotateBackup(tag: "before-reset")
        try store.save(fresh)
        ledger = fresh
        let entry = AuditEntry(
            action: .ledgerReset,
            entityKind: "ledger",
            summary: "Reset ledger to fresh \(fresh.currencyCode) defaults",
            changedFields: ["ledger"]
        )
        try? auditLog?.reset(withInitialEntry: entry)
    }

    public func reload() throws {
        let stored = try store.load()
        try stored.validate()
        ledger = stored
    }
}
