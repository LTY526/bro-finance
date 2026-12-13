import Application
import Domain
import Foundation
import Infrastructure

typealias AppModel = LedgerSession

extension LedgerSession {
    var currencyCode: String { ledger.currencyCode }
    var canChangeCurrency: Bool { ledger.canChangeCurrency }

    convenience init(store: any PurchaseStore, locale: Locale) throws {
        let accounts = [
            Account(name: "Bank", kind: .bank), Account(name: "Wallet", kind: .wallet),
            Account(name: "Cash", kind: .cash), Account(name: "Card", kind: .creditCard)
        ]
        let local = locale.currency?.identifier ?? "USD"
        let code = Ledger.supportedCurrencies.contains(local) ? local : "USD"
        try self.init(store: store, initial: Ledger(accounts: accounts, currencyCode: code))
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

    func accountName(_ id: UUID) -> String {
        ledger.accounts.first(where: { $0.id == id })?.name ?? "Unknown account"
    }
}
