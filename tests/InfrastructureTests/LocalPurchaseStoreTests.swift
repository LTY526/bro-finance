import Application
import Domain
import Foundation
import Infrastructure
import Testing

private func withFile(_ test: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try test(directory.appending(path: "ledger.json"))
}

@Test func dinnerAcrossMonths() throws {
    try withFile { url in
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let jan = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 31)))
        let feb = try #require(calendar.date(byAdding: .day, value: 1, to: jan))
        let card = Account(name: "Card", kind: .creditCard)
        let bank = Account(name: "Bank", kind: .bank)
        let wallet = Account(name: "Wallet", kind: .wallet)
        let cash = Account(name: "Cash", kind: .cash)
        let a = Share(name: "A", amount: 2500)
        let b = Share(name: "B", amount: 2500)
        let c = Share(name: "C", amount: 2500)
        var bill = Purchase(title: "Dinner", category: "Food", accountID: card.id, total: 10_000, date: jan)
        let store = LocalPurchaseStore(url: url)
        var session = try LedgerSession(store: store)
        #expect(session.ledger == Ledger())
        for account in [card, bank, wallet, cash] { try session.saveAccount(account) }
        try session.savePurchase(bill)
        #expect(try store.load().spent(in: jan, calendar: calendar) == 10_000)
        bill.shares = [a, b, c]
        #expect(bill.personalShare == 2500)
        #expect(bill.outstanding == 7500)
        try session.savePurchase(bill)
        #expect(session.ledger.purchases.count == 1)
        #expect(session.ledger.balance(for: card.id) == -10_000)
        #expect(session.ledger.balance(for: bank.id) == 0)
        #expect(session.ledger.spent(in: jan, calendar: calendar) == 10_000)
        #expect(session.ledger.outstanding == 7500)

        let first = Repayment(shareID: a.id, accountID: bank.id, amount: 2500, date: jan)
        try session.record(first, for: bill.id)
        try session.record(first, for: bill.id)
        #expect(session.ledger.outstanding == 5000)
        #expect(session.ledger.spent(in: jan, calendar: calendar) == 7500)
        try session.record(Repayment(shareID: b.id, accountID: wallet.id, amount: 1000, date: jan), for: bill.id)
        session = try LedgerSession(store: LocalPurchaseStore(url: url))
        #expect(session.ledger.outstanding == 4000)
        #expect(session.ledger.spent(in: jan, calendar: calendar) == 6500)
        #expect(session.ledger.purchases[0].remaining(for: b.id) == 1500)
        #expect(session.ledger.purchases[0].remaining(for: c.id) == 2500)
        try session.record(Repayment(shareID: b.id, accountID: cash.id, amount: 1500, date: feb), for: bill.id)
        let last = Repayment(shareID: c.id, accountID: bank.id, amount: 2500, date: feb)
        try session.record(last, for: bill.id)
        #expect(session.ledger.outstanding == 0)
        #expect(session.ledger.balance(for: bank.id) == 5000)
        #expect(session.ledger.balance(for: wallet.id) == 1000)
        #expect(session.ledger.balance(for: cash.id) == 1500)
        #expect(session.ledger.balance(for: card.id) == -10_000)
        #expect(session.ledger.spent(in: jan, calendar: calendar) == 2500)
        #expect(session.ledger.spent(in: feb, calendar: calendar) == 0)

        try session.undo(repaymentID: last.id, for: bill.id)
        session = try LedgerSession(store: store)
        #expect(throws: (any Error).self) { try session.record(last, for: bill.id) }
        #expect(session.ledger.balance(for: bank.id) == 2500)
        #expect(session.ledger.purchases[0].remaining(for: c.id) == 2500)
        #expect(session.ledger.spent(in: jan, calendar: calendar) == 5000)
        try session.record(Repayment(shareID: c.id, accountID: cash.id, amount: 2500, date: feb), for: bill.id)
        let corrected = try store.load()
        #expect(corrected.outstanding == 0)
        #expect(corrected.balance(for: cash.id) == 4000)
        #expect(corrected.balance(for: card.id) == -10_000)
        #expect(corrected.spent(in: jan, calendar: calendar) == 2500)
    }
}

@Test func damagedAndUnsupportedFilesStayIntact() throws {
    try withFile { url in
        let store = LocalPurchaseStore(url: url)
        let invalid = Ledger(accounts: [Account(name: " ", kind: .bank)])
        struct Document: Encodable {
            let version: Int
            let ledger: Ledger
        }
        for bytes in [
            Data("bad json".utf8),
            try JSONEncoder().encode(Document(version: 999, ledger: Ledger())),
            try JSONEncoder().encode(Document(version: 1, ledger: invalid))
        ] {
            try bytes.write(to: url)
            #expect(throws: (any Error).self) { try store.load() }
            #expect(throws: (any Error).self) { try store.save(Ledger()) }
            #expect(try Data(contentsOf: url) == bytes)
        }
        try FileManager.default.removeItem(at: url)
        try store.save(Ledger())
        #expect(throws: (any Error).self) { try store.save(invalid) }
        #expect(try store.load() == Ledger())
    }
}

@Test func futureSchemaDoesNotNeedCurrentFields() throws {
    try withFile { url in
        let bytes = Data(#"{"version":2,"futureTransactions":[]}"#.utf8)
        try bytes.write(to: url)
        let store = LocalPurchaseStore(url: url)
        #expect(throws: LedgerFileError.unsupportedVersion(2)) { try store.load() }
        #expect(throws: LedgerFileError.changed) { try store.save(Ledger()) }
        #expect(try Data(contentsOf: url) == bytes)
    }
}

@Test func separateSessionsCannotSilentlyOverwriteEachOther() throws {
    try withFile { url in
        let first = try LedgerSession(store: LocalPurchaseStore(url: url))
        let second = try LedgerSession(store: LocalPurchaseStore(url: url))
        let original = Account(name: "Cash", kind: .cash, openingBalance: 2_500)
        try first.saveAccount(original)
        #expect(throws: LedgerFileError.changed) {
            try second.saveAccount(Account(name: "Card", kind: .creditCard))
        }
        #expect(second.ledger.accounts.isEmpty)
        #expect(try LocalPurchaseStore(url: url).load().accounts == [original])
    }
}

@Test func startupCurrencyAndExchangeRatesSurviveReopening() throws {
    try withFile { url in
        let bank = Account(name: "Bank", kind: .bank, currencyCode: "MYR")
        let seed = Ledger(accounts: [bank], currencyCode: "MYR")
        let session = try LedgerSession(store: LocalPurchaseStore(url: url), initial: seed)
        #expect(session.ledger.currencyCode == "MYR")
        try session.setExchangeRate(3.54, for: "SGD")
        try session.savePurchase(Purchase(title: "Dinner", category: "Food", accountID: bank.id, total: 100, date: .now))
        try session.changeCurrency("SGD")
        let reopened = try LedgerSession(store: LocalPurchaseStore(url: url), initial: seed)
        #expect(reopened.ledger.currencyCode == "SGD")
        #expect(reopened.ledger.purchases.count == 1)
        #expect(reopened.ledger.accounts == [bank])
        #expect(reopened.ledger.accounts[0].currencyCode == "MYR")
        #expect(abs(reopened.ledger.rate(from: "SGD", to: "MYR") - 3.54) < 1e-12)
    }
}

@Test func legacyLedgerJSONWithoutMultiCurrencyFieldsLoadsCleanly() throws {
    try withFile { url in
        struct LegacyAccount: Encodable {
            let id: UUID
            let name: String
            let kind: AccountKind
            let openingBalance: Int64
        }
        struct LegacyPurchase: Encodable {
            let id: UUID
            let title: String
            let category: String
            let accountID: UUID
            let total: Int64
            let date: Date
            let shares: [Share]
            let repayments: [Repayment]
        }
        struct LegacyLedger: Encodable {
            let currencyCode: String
            let accounts: [LegacyAccount]
            let purchases: [LegacyPurchase]
        }
        struct LegacyDocument: Encodable {
            let version: Int
            let ledger: LegacyLedger
        }

        let accountID = UUID()
        let purchaseID = UUID()
        let doc = LegacyDocument(
            version: 1,
            ledger: LegacyLedger(
                currencyCode: "MYR",
                accounts: [LegacyAccount(id: accountID, name: "Bank", kind: .bank, openingBalance: 10_000)],
                purchases: [LegacyPurchase(
                    id: purchaseID, title: "Coffee", category: "Food", accountID: accountID,
                    total: 850, date: Date(timeIntervalSince1970: 1_700_000_000), shares: [], repayments: []
                )]
            )
        )
        let bytes = try JSONEncoder().encode(doc)
        try bytes.write(to: url)

        let store = LocalPurchaseStore(url: url)
        let loaded = try store.load()
        #expect(loaded.currencyCode == "MYR")
        #expect(loaded.exchangeRates.isEmpty)
        #expect(loaded.accounts.count == 1)
        #expect(loaded.accounts[0].currencyCode == "USD")
        #expect(loaded.purchases.count == 1)
        #expect(loaded.purchases[0].id == purchaseID)
        #expect(loaded.purchases[0].originalCurrency == nil)
        #expect(loaded.purchases[0].originalTotal == nil)
        #expect(loaded.purchases[0].exchangeRate == nil)
        #expect(loaded.purchases[0].destinationTotal == nil)
    }
}
