import Domain
import Foundation

public extension LedgerSession {
    func saveInvestmentValuation(_ valuation: InvestmentValuation) throws {
        try commit(audit: { _, after, _ in
            let acc = after.accounts.first(where: { $0.id == valuation.accountID })
            let name = acc?.name ?? "Investment"
            let currency = acc?.currencyCode ?? after.currencyCode
            return AuditEntry(
                action: .valuationSaved,
                entityKind: "account",
                entityID: valuation.accountID,
                summary: "Recorded valuation for \(name) (\(AuditEntry.formatCents(valuation.valueCents, currency: currency)))",
                redactedSummary: "Recorded valuation for \(name)",
                changedFields: ["investmentValuations"]
            )
        }) { try $0.saveInvestmentValuation(valuation) }
    }

    func deleteInvestmentValuation(id: UUID) throws {
        try commit(audit: { before, _, _ in
            let val = before.investmentValuations.first(where: { $0.id == id })
            let name = val.flatMap { v in before.accounts.first(where: { $0.id == v.accountID })?.name } ?? "Investment"
            return AuditEntry(
                action: .valuationDeleted,
                entityKind: "account",
                entityID: val?.accountID,
                summary: "Deleted valuation for \(name)",
                changedFields: ["investmentValuations"]
            )
        }) { try $0.deleteInvestmentValuation(id: id) }
    }
}
