import Application
import Domain
import Foundation
import Infrastructure

typealias AppModel = LedgerSession

struct ShortcutPrivacySettings: Sendable, Equatable {
    let hideBalances: Bool
    let biometricLockEnabled: Bool

    var masksAccountBalances: Bool {
        hideBalances || biometricLockEnabled
    }
}

@MainActor
enum AppSessionRegistry {
    static weak var liveModel: AppModel?
    static weak var livePrivacy: PrivacyLock?
    static var ledgerURL: URL = defaultLedgerURL()

    static func defaultLedgerURL() -> URL {
        if let runID = ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] {
            let id = UUID(uuidString: runID) ?? UUID()
            return URL.temporaryDirectory.appending(path: "\(id).json")
        }
        return URL.applicationSupportDirectory.appending(path: "ledger.json")
    }

    static func defaultLocale() -> Locale {
        if ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] != nil {
            return Locale(identifier: "en_US")
        }
        return Locale.current
    }

    static func register(model: AppModel, url: URL) {
        liveModel = model
        ledgerURL = url
    }

    static func register(privacy: PrivacyLock) {
        livePrivacy = privacy
    }

    static func resolveSession() throws -> (session: AppModel, isLive: Bool) {
        if let liveModel {
            return (liveModel, true)
        }
        let session = try AppModel(store: LocalPurchaseStore(url: ledgerURL), locale: defaultLocale())
        return (session, false)
    }

    static func currentPrivacySettings() -> ShortcutPrivacySettings {
        if let livePrivacy {
            return ShortcutPrivacySettings(
                hideBalances: livePrivacy.hideBalances,
                biometricLockEnabled: livePrivacy.biometricLockEnabled
            )
        }
        if ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] != nil {
            return ShortcutPrivacySettings(hideBalances: false, biometricLockEnabled: false)
        }
        let defaults = UserDefaults.standard
        return ShortcutPrivacySettings(
            hideBalances: defaults.bool(forKey: "hideBalances"),
            biometricLockEnabled: defaults.bool(forKey: "biometricLockEnabled")
        )
    }
}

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

    @MainActor
    static func open() throws -> AppModel {
        let url = AppSessionRegistry.defaultLedgerURL()
        let locale = AppSessionRegistry.defaultLocale()
        let model = try AppModel(store: LocalPurchaseStore(url: url), locale: locale)
        AppSessionRegistry.register(model: model, url: url)
        return model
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
