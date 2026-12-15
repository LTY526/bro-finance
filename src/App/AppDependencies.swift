import Application
import Domain
import Foundation
import Infrastructure

typealias AppModel = LedgerSession

extension LedgerSession {
    var currencyCode: String { ledger.currencyCode }
    var canChangeCurrency: Bool { ledger.canChangeCurrency }

    convenience init(store: any PurchaseStore, locale: Locale) throws {
        let local = locale.currency?.identifier ?? "USD"
        let code = Ledger.supportedCurrencies.contains(local) ? local : "USD"
        try self.init(store: store, initial: Self.freshLedger(currency: code))
    }

    static func freshLedger(currency code: String) -> Ledger {
        let accounts = [
            Account(name: "Bank", kind: .bank, currencyCode: code),
            Account(name: "Wallet", kind: .wallet, currencyCode: code),
            Account(name: "Cash", kind: .cash, currencyCode: code),
            Account(name: "Card", kind: .creditCard, currencyCode: code)
        ]
        return Ledger(accounts: accounts, currencyCode: code)
    }

    static func open() throws -> AppModel {
        var url = URL.applicationSupportDirectory.appending(path: "ledger.json")
        var locale = Locale.current
        if let runID = ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] {
            let id = UUID(uuidString: runID) ?? UUID()
            url = URL.temporaryDirectory.appending(path: "\(id).json")
            locale = Locale(identifier: "en_US")
        }
        return try AppModel(store: LocalPurchaseStore(url: url), locale: locale)
    }

    func money(_ cents: Int64) -> String {
        MoneyInput.display(cents, currency: currencyCode)
    }

    func money(_ cents: Int64, currency: String) -> String {
        MoneyInput.display(cents, currency: currency)
    }

    func accountCurrency(_ id: UUID) -> String {
        ledger.currency(for: id)
    }

    func accountName(_ id: UUID) -> String {
        ledger.accounts.first(where: { $0.id == id })?.name ?? "Unknown account"
    }

    func availableBalance(for accountID: UUID) -> Int64 {
        ledger.availableBalance(for: accountID)
    }

    func goalName(_ id: UUID) -> String {
        ledger.savingsGoals.first(where: { $0.id == id })?.name ?? "Savings goal"
    }

    func investmentSummary(
        for accountID: UUID,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> InvestmentAccountSummary {
        ledger.investmentSummary(for: accountID, asOf: now, calendar: calendar)
    }

    func investmentsPortfolioSummary(
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> InvestmentsPortfolioSummary {
        ledger.investmentsPortfolioSummary(asOf: now, calendar: calendar)
    }

    func investmentBalanceBefore(
        accountID: UUID,
        on date: Date,
        excludingValuationID: UUID? = nil
    ) -> Int64 {
        ledger.investmentBalanceBefore(
            accountID: accountID,
            on: date,
            excludingValuationID: excludingValuationID
        )
    }

    func balanceHistory(
        accountID: UUID? = nil,
        granularity: HistoryGranularity = .month,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> BalanceHistorySeries {
        ledger.balanceHistory(
            accountID: accountID,
            granularity: granularity,
            asOf: now,
            calendar: calendar
        )
    }
}
