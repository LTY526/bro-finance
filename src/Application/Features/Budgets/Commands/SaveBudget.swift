import Domain
import Foundation

public extension LedgerSession {
    func saveBudget(_ budget: Budget) throws {
        try commit(audit: { _, after, _ in
            let target = budget.category ?? "Overall"
            return AuditEntry(
                action: .budgetSaved,
                entityKind: "budget",
                entityID: budget.id,
                summary: "Saved \(target) budget (\(AuditEntry.formatCents(budget.limit, currency: after.currencyCode)))",
                redactedSummary: "Saved \(target) budget",
                changedFields: ["limit"]
            )
        }) { try $0.saveBudget(budget) }
    }

    func deleteBudget(id: UUID) throws {
        try commit(audit: { before, _, _ in
            let target = before.budgets.first(where: { $0.id == id })?.category ?? "Overall"
            return AuditEntry(
                action: .budgetDeleted,
                entityKind: "budget",
                entityID: id,
                summary: "Deleted \(target) budget",
                changedFields: ["deleted"]
            )
        }) { try $0.deleteBudget(id: id) }
    }
}
