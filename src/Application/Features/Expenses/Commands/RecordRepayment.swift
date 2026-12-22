import Domain
import Foundation

public extension LedgerSession {
    func record(_ repayment: Repayment, for purchaseID: UUID, settleShare: Bool = false, now: Date = .now) throws {
        try commit(audit: { _, after, _ in
            let title = after.purchases.first(where: { $0.id == purchaseID })?.title ?? "Transaction"
            let currency = after.currency(for: repayment.accountID)
            let credited = repayment.creditedAmount ?? repayment.amount
            return AuditEntry(
                timestamp: now,
                action: .repaymentRecorded,
                entityKind: "purchase",
                entityID: purchaseID,
                summary: "Recorded repayment for \(title) (\(AuditEntry.formatCents(credited, currency: currency)))",
                redactedSummary: "Recorded repayment for \(title)",
                changedFields: settleShare ? ["repayments", "shares"] : ["repayments"]
            )
        }) { try $0.record(repayment, for: purchaseID, settleShare: settleShare, now: now) }
    }

    func setSettled(_ settled: Bool, shareID: UUID, for purchaseID: UUID, now: Date = .now) throws {
        try commit(audit: { _, after, _ in
            let title = after.purchases.first(where: { $0.id == purchaseID })?.title ?? "Transaction"
            return AuditEntry(
                timestamp: now,
                action: .shareSettled,
                entityKind: "purchase",
                entityID: purchaseID,
                summary: "\(settled ? "Settled" : "Reopened") split on \(title)",
                changedFields: ["shares"]
            )
        }) { try $0.setSettled(settled, for: shareID, in: purchaseID, now: now) }
    }

    func undo(repaymentID: UUID, for purchaseID: UUID, now: Date = .now) throws {
        try commit(audit: { before, _, _ in
            let purchase = before.purchases.first(where: { $0.id == purchaseID })
            let title = purchase?.title ?? "Transaction"
            let removed = purchase?.repayments.first(where: { $0.id == repaymentID })
            let amountText = removed.map {
                " (\(AuditEntry.formatCents($0.creditedAmount ?? $0.amount, currency: before.currency(for: $0.accountID))))"
            } ?? ""
            return AuditEntry(
                timestamp: now,
                action: .repaymentUndone,
                entityKind: "purchase",
                entityID: purchaseID,
                summary: "Undid repayment on \(title)\(amountText)",
                redactedSummary: "Undid repayment on \(title)",
                changedFields: ["repayments"]
            )
        }) { try $0.undo(repaymentID: repaymentID, for: purchaseID, now: now) }
    }
}
