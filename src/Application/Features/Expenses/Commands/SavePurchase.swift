import Domain
import Foundation

public extension LedgerSession {
    func savePurchase(_ purchase: Purchase, now: Date = .now) throws {
        try commit(audit: { before, after, _ in
            let currency = after.currency(for: purchase.accountID)
            if let old = before.purchases.first(where: { $0.id == purchase.id }) {
                var changed: [String] = []
                if old.title != purchase.title { changed.append("title") }
                if old.category != purchase.category { changed.append("category") }
                if old.total != purchase.total { changed.append("total") }
                if old.accountID != purchase.accountID { changed.append("account") }
                if old.destinationAccountID != purchase.destinationAccountID { changed.append("destinationAccount") }
                if old.date != purchase.date { changed.append("date") }
                if old.tags != purchase.tags { changed.append("tags") }
                if old.shares != purchase.shares { changed.append("shares") }
                if old.receipts != purchase.receipts { changed.append("receipts") }
                if old.originalCurrency != purchase.originalCurrency || old.originalTotal != purchase.originalTotal || old.exchangeRate != purchase.exchangeRate || old.destinationTotal != purchase.destinationTotal {
                    changed.append("fx")
                }
                let amountPart = old.total != purchase.total
                    ? " (\(AuditEntry.formatCents(old.total, currency: before.currency(for: old.accountID))) → \(AuditEntry.formatCents(purchase.total, currency: currency)))"
                    : " (\(AuditEntry.formatCents(purchase.total, currency: currency)))"
                return AuditEntry(
                    timestamp: now,
                    action: .purchaseUpdated,
                    entityKind: "purchase",
                    entityID: purchase.id,
                    summary: "Updated \(purchase.title)\(amountPart)",
                    redactedSummary: "Updated \(purchase.title)",
                    changedFields: changed
                )
            } else {
                return AuditEntry(
                    timestamp: now,
                    action: .purchaseCreated,
                    entityKind: "purchase",
                    entityID: purchase.id,
                    summary: "Created \(purchase.kind.rawValue) \(purchase.title) (\(AuditEntry.formatCents(purchase.total, currency: currency)))",
                    redactedSummary: "Created \(purchase.kind.rawValue) \(purchase.title)",
                    changedFields: ["total", "category", "account"]
                )
            }
        }) { try $0.save(purchase, now: now) }
    }

    func deletePurchase(id: UUID) throws {
        try commit(audit: { before, _, _ in
            guard let old = before.purchases.first(where: { $0.id == id }) else { return nil }
            let currency = before.currency(for: old.accountID)
            return AuditEntry(
                action: .purchaseDeleted,
                entityKind: "purchase",
                entityID: id,
                summary: "Deleted \(old.kind.rawValue) \(old.title) (\(AuditEntry.formatCents(old.total, currency: currency)))",
                redactedSummary: "Deleted \(old.kind.rawValue) \(old.title)",
                changedFields: ["deleted"]
            )
        }) { try $0.deletePurchase(id: id) }
    }
}
