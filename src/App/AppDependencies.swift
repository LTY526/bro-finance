import Application
import Domain
import Foundation
import Infrastructure
import UIKit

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
    static var auditLogURL: URL = defaultAuditLogURL()

    static var isRunningTests: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["BRO_FINANCE_TEST_LEDGER"] != nil || env["XCTestConfigurationFilePath"] != nil
    }

    static func sanitizedTestRunID(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        guard let rawRunID = environment["BRO_FINANCE_TEST_LEDGER"] else { return nil }
        let trimmed = rawRunID.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = UUID(uuidString: trimmed) {
            return uuid.uuidString
        }
        let cleaned = trimmed.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return cleaned.isEmpty ? "temporary" : cleaned
    }

    static func defaultLedgerURL() -> URL {
        if let safeID = sanitizedTestRunID() {
            return URL.temporaryDirectory.appending(path: "\(safeID).json")
        }
        return URL.applicationSupportDirectory.appending(path: "ledger.json")
    }

    static func defaultAuditLogURL() -> URL {
        if let safeID = sanitizedTestRunID() {
            return URL.temporaryDirectory.appending(path: "\(safeID)-audit-log.jsonl")
        }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return URL.temporaryDirectory.appending(path: "xctest-audit-log.jsonl")
        }
        return URL.applicationSupportDirectory.appending(path: "audit-log.jsonl")
    }

    static func makeAuditLogStore(url: URL = defaultAuditLogURL()) -> AuditLogStore {
        AuditLogStore(url: url, canAccessProtectedData: {
            if Thread.isMainThread {
                return MainActor.assumeIsolated { UIApplication.shared.isProtectedDataAvailable }
            }
            return DispatchQueue.main.sync {
                MainActor.assumeIsolated { UIApplication.shared.isProtectedDataAvailable }
            }
        })
    }

    static func defaultLocale() -> Locale {
        if ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] != nil {
            return Locale(identifier: "en_US")
        }
        return Locale.current
    }

    static func register(model: AppModel, url: URL, auditLogURL: URL? = nil) {
        liveModel = model
        ledgerURL = url
        if let auditLogURL {
            self.auditLogURL = auditLogURL
        } else if let modelAuditURL = (model.auditLog as? AuditLogStore)?.fileURL {
            self.auditLogURL = modelAuditURL
        } else {
            self.auditLogURL = url.deletingLastPathComponent().appendingPathComponent("audit-log.jsonl", isDirectory: false)
        }
    }

    static func register(privacy: PrivacyLock) {
        livePrivacy = privacy
    }

    static func resolveSession() throws -> (session: AppModel, isLive: Bool) {
        if let liveModel {
            return (liveModel, true)
        }
        let auditStore = makeAuditLogStore(url: auditLogURL)
        let session = try AppModel(store: LocalPurchaseStore(url: ledgerURL), locale: defaultLocale(), auditLog: auditStore)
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

    convenience init(store: any PurchaseStore, locale: Locale, auditLog: (any AuditLogStoreProtocol)? = nil) throws {
        let local = locale.currency?.identifier ?? "USD"
        let code = Ledger.supportedCurrencies.contains(local) ? local : "USD"
        try self.init(store: store, initial: Self.freshLedger(currency: code), auditLog: auditLog)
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
        let auditURL = AppSessionRegistry.defaultAuditLogURL()
        let locale = AppSessionRegistry.defaultLocale()
        let auditStore = AppSessionRegistry.makeAuditLogStore(url: auditURL)
        let model = try AppModel(store: LocalPurchaseStore(url: url), locale: locale, auditLog: auditStore)
        AppSessionRegistry.auditLogURL = auditURL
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
