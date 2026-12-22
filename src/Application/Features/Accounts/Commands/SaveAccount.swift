import Domain
import Foundation

public extension LedgerSession {
    func saveAccount(_ account: Account) throws {
        try commit(audit: { before, _, _ in
            if let old = before.accounts.first(where: { $0.id == account.id }) {
                var changed: [String] = []
                if old.name != account.name { changed.append("name") }
                if old.kind != account.kind { changed.append("kind") }
                if old.openingBalance != account.openingBalance { changed.append("openingBalance") }
                if old.currencyCode != account.currencyCode { changed.append("currencyCode") }
                if old.includeInTotals != account.includeInTotals { changed.append("includeInTotals") }
                if old.creditCardConfig != account.creditCardConfig { changed.append("creditCardConfig") }
                if old.loanConfig != account.loanConfig { changed.append("loanConfig") }
                let openingPart = old.openingBalance != account.openingBalance
                    ? " (opening \(AuditEntry.formatCents(old.openingBalance, currency: old.currencyCode)) → \(AuditEntry.formatCents(account.openingBalance, currency: account.currencyCode)))"
                    : ""
                return AuditEntry(
                    action: .accountUpdated,
                    entityKind: "account",
                    entityID: account.id,
                    summary: "Updated account \(account.name)\(openingPart)",
                    redactedSummary: "Updated account \(account.name)",
                    changedFields: changed
                )
            } else {
                return AuditEntry(
                    action: .accountCreated,
                    entityKind: "account",
                    entityID: account.id,
                    summary: "Created \(account.kind.rawValue) account \(account.name) (\(AuditEntry.formatCents(account.openingBalance, currency: account.currencyCode)))",
                    redactedSummary: "Created \(account.kind.rawValue) account \(account.name)",
                    changedFields: ["name", "kind", "openingBalance"]
                )
            }
        }) { try $0.save(account) }
    }

    func setAccountArchived(_ archived: Bool, id: UUID) throws {
        try commit(audit: { _, after, _ in
            let name = after.accounts.first(where: { $0.id == id })?.name ?? "Account"
            return AuditEntry(
                action: .accountUpdated,
                entityKind: "account",
                entityID: id,
                summary: "\(archived ? "Archived" : "Unarchived") account \(name)",
                changedFields: ["isArchived"]
            )
        }) { try $0.setAccountArchived(archived, id: id) }
    }

    func reorderAccounts(ids: [UUID]) throws {
        try commit(audit: { _, _, _ in
            AuditEntry(action: .settingsUpdated, entityKind: "account", summary: "Reordered accounts", changedFields: ["accounts"])
        }) { try $0.reorderAccounts(ids: ids) }
    }

    func reorderAccountGroups(_ order: [AccountKind]) throws {
        try commit(audit: { _, _, _ in
            AuditEntry(action: .settingsUpdated, entityKind: "account", summary: "Reordered account groups", changedFields: ["accountGroupOrder"])
        }) { try $0.reorderAccountGroups(order) }
    }

    func setAccountTransferAsExpense(_ enabled: Bool, category: String? = nil, id: UUID) throws {
        try commit(audit: { _, after, _ in
            let name = after.accounts.first(where: { $0.id == id })?.name ?? "Account"
            return AuditEntry(
                action: .accountUpdated,
                entityKind: "account",
                entityID: id,
                summary: "\(enabled ? "Enabled" : "Disabled") transfer-as-expense for \(name)",
                changedFields: ["countTransfersAsExpense", "transferExpenseCategory"]
            )
        }) { try $0.setAccountTransferAsExpense(enabled, category: category, id: id) }
    }

    func syncLoanBalance(accountID: UUID, targetRemainingPrincipal: Int64, asOf date: Date = .now, now: Date = .now) throws {
        try commit(audit: { _, after, _ in
            let account = after.accounts.first(where: { $0.id == accountID })
            let name = account?.name ?? "Loan"
            let currency = account?.currencyCode ?? after.currencyCode
            return AuditEntry(
                timestamp: now,
                action: .loanBalanceSynced,
                entityKind: "account",
                entityID: accountID,
                summary: "Synced loan \(name) to \(AuditEntry.formatCents(targetRemainingPrincipal, currency: currency))",
                redactedSummary: "Synced loan balance for \(name)",
                changedFields: ["balanceAdjustments", "loanConfig.lastSyncedAt"]
            )
        }) { try $0.syncLoanBalance(accountID: accountID, targetRemainingPrincipal: targetRemainingPrincipal, asOf: date, now: now) }
    }

    func updateLoanRate(accountID: UUID, newRate: Double, effectiveDate: Date = .now, note: String? = nil) throws {
        try commit(audit: { _, after, _ in
            let name = after.accounts.first(where: { $0.id == accountID })?.name ?? "Loan"
            return AuditEntry(
                action: .loanRateUpdated,
                entityKind: "account",
                entityID: accountID,
                summary: String(format: "Updated %@ interest rate to %.2f%%", name, newRate),
                changedFields: ["loanConfig.rateHistory"]
            )
        }) { try $0.updateLoanRate(accountID: accountID, newRate: newRate, effectiveDate: effectiveDate, note: note) }
    }

    func deleteAccount(id: UUID) throws {
        try commit(audit: { before, _, _ in
            let name = before.accounts.first(where: { $0.id == id })?.name ?? "Account"
            return AuditEntry(
                action: .accountDeleted,
                entityKind: "account",
                entityID: id,
                summary: "Deleted account \(name)",
                changedFields: ["isDeleted"]
            )
        }) { try $0.deleteAccount(id: id) }
    }

    func changeCurrency(_ code: String) throws {
        try commit(audit: { before, after, _ in
            AuditEntry(
                action: .currencyChanged,
                entityKind: "settings",
                summary: "Changed main currency from \(before.currencyCode) to \(after.currencyCode)",
                changedFields: ["currencyCode", "exchangeRates"]
            )
        }) { try $0.changeCurrency(code) }
    }

    func setExchangeRate(_ rate: Double, for currency: String, now: Date = .now, calendar: Calendar = .current) throws {
        try commit(audit: { _, after, _ in
            AuditEntry(
                timestamp: now,
                action: .exchangeRateUpdated,
                entityKind: "exchangeRate",
                summary: "Pinned 1 \(currency) = \(rate) \(after.currencyCode)",
                changedFields: ["exchangeRates", "pinnedExchangeRateCurrencies", "exchangeRateHistory"]
            )
        }) { try $0.setExchangeRate(rate, for: currency, now: now, calendar: calendar) }
    }

    func resetExchangeRate(for currency: String, now: Date = .now, calendar: Calendar = .current) throws {
        try commit(audit: { _, _, _ in
            AuditEntry(
                timestamp: now,
                action: .exchangeRateUpdated,
                entityKind: "exchangeRate",
                summary: "Reset \(currency) exchange rate to live/default",
                changedFields: ["exchangeRates", "pinnedExchangeRateCurrencies", "exchangeRateHistory"]
            )
        }) { $0.resetExchangeRate(for: currency, now: now, calendar: calendar) }
    }

    func setHistoricalFXMode(_ mode: HistoricalFXMode) throws {
        try commit(audit: { _, _, _ in
            let label = mode == .transactionDate ? "Transaction date rate" : "Current rate"
            return AuditEntry(
                action: .historicalFXModeChanged,
                entityKind: "settings",
                summary: "Set past reports FX mode to \(label)",
                changedFields: ["historicalFXMode"]
            )
        }) { $0.setHistoricalFXMode(mode) }
    }

    func applyFXSyncSnapshot(_ snapshot: ExchangeRateSnapshot, now: Date = .now, calendar: Calendar = .current) throws {
        try commit(audit: { _, _, _ in
            AuditEntry(
                timestamp: now,
                action: .exchangeRatesSynced,
                entityKind: "exchangeRate",
                summary: "Synced exchange rates (\(snapshot.day))",
                changedFields: ["exchangeRates", "exchangeRateHistory"]
            )
        }) { $0.applyFXSyncSnapshot(snapshot, now: now, calendar: calendar) }
    }
}
