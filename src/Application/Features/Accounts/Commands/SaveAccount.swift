import Domain
import Foundation

public extension LedgerSession {
    func saveAccount(_ account: Account) throws {
        try commit { try $0.save(account) }
    }

    func setAccountArchived(_ archived: Bool, id: UUID) throws {
        try commit { try $0.setAccountArchived(archived, id: id) }
    }

    func reorderAccounts(ids: [UUID]) throws {
        try commit { try $0.reorderAccounts(ids: ids) }
    }

    func reorderAccountGroups(_ order: [AccountKind]) throws {
        try commit { try $0.reorderAccountGroups(order) }
    }

    func setAccountTransferAsExpense(_ enabled: Bool, category: String? = nil, id: UUID) throws {
        try commit { try $0.setAccountTransferAsExpense(enabled, category: category, id: id) }
    }

    func syncLoanBalance(accountID: UUID, targetRemainingPrincipal: Int64, asOf date: Date = .now, now: Date = .now) throws {
        try commit { try $0.syncLoanBalance(accountID: accountID, targetRemainingPrincipal: targetRemainingPrincipal, asOf: date, now: now) }
    }

    func updateLoanRate(accountID: UUID, newRate: Double, effectiveDate: Date = .now, note: String? = nil) throws {
        try commit { try $0.updateLoanRate(accountID: accountID, newRate: newRate, effectiveDate: effectiveDate, note: note) }
    }

    func deleteAccount(id: UUID) throws {
        try commit { try $0.deleteAccount(id: id) }
    }

    func changeCurrency(_ code: String) throws {
        try commit { try $0.changeCurrency(code) }
    }

    func setExchangeRate(_ rate: Double, for currency: String, now: Date = .now, calendar: Calendar = .current) throws {
        try commit { try $0.setExchangeRate(rate, for: currency, now: now, calendar: calendar) }
    }

    func resetExchangeRate(for currency: String) throws {
        try commit { $0.resetExchangeRate(for: currency) }
    }

    func setHistoricalFXMode(_ mode: HistoricalFXMode) throws {
        try commit { $0.setHistoricalFXMode(mode) }
    }

    func applyFXSyncSnapshot(_ snapshot: ExchangeRateSnapshot) throws {
        try commit { $0.applyFXSyncSnapshot(snapshot) }
    }
}
