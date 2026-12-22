import Application
import Domain
import Foundation
import Infrastructure
import Testing

private func backupFixture() -> Ledger {
    let bank = Account(name: "Bank, Main", kind: .bank)
    let wallet = Account(name: "Travel", kind: .wallet, currencyCode: "EUR", isArchived: true)
    let deleted = Account(name: "Old", kind: .cash, isDeleted: true)
    let group = CategoryGroupDefinition(kind: .expense, name: "Trips", icon: "airplane", subcategories: ["Meals"])
    let date = Date(timeIntervalSince1970: 1_735_689_600.123456)
    let friend = Share(name: "Jo", amount: 5000, isSettled: true)
    let repayment = Repayment(shareID: friend.id, accountID: wallet.id, amount: 2550,
                              date: date.addingTimeInterval(125.75), creditedAmount: 2040, exchangeRate: 0.8)
    let dinner = Purchase(title: "Cafe, \"table\"\n2", category: "Trips/Meals", accountID: bank.id,
                          total: 10000, date: date, shares: [friend], splitMethod: .custom, repayments: [repayment],
                          originalCurrency: "EUR", originalTotal: 8000, exchangeRate: 1.25, tags: ["work", "trip"])
    let transfer = Purchase(kind: .transfer, title: "Top\rup", category: "Transfer", accountID: bank.id,
                            destinationAccountID: wallet.id, total: 2550, date: date.addingTimeInterval(86400),
                            exchangeRate: 0.8, destinationTotal: 2040)
    return Ledger(accounts: [bank, wallet, deleted], purchases: [dinner, transfer], exchangeRates: ["EUR": 1.25],
                  categories: CategoryGroupDefinition.defaultGroups + [group], monthStartDay: 25)
}

@Test func versionThreeBackupRoundTripsFullLedger() throws {
    let ledger = backupFixture()
    let date = Date(timeIntervalSince1970: 0)
    let data = try LedgerBackup.exportJSON(ledger, appVersion: "0.6.0", exportedAt: date)
    let json = String(decoding: data, as: UTF8.self)
    #expect(json.contains("\"schemaVersion\" : 3"))
    #expect(json.contains("1970-01-01T00:00:00"))
    #expect(json.contains("\"appVersion\" : \"0.6.0\""))
    #expect(try LedgerBackup.parseJSON(data) == ledger)
    #expect(LedgerBackup.backupFilename(date: date) == "bro-finance-backup-1970-01-01.zip")
    #expect(LedgerBackup.csvFilename(date: date) == "bro-finance-transactions-1970-01-01.csv")
}

@Test func rejectedRestoresLeaveOriginalBytesAndSessionIntact() throws {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "ledger.json")
    let original = Ledger(accounts: [Account(name: "Cash", kind: .cash)])
    let session = try LedgerSession(store: LocalPurchaseStore(url: url), initial: original)
    let bytes = try Data(contentsOf: url)
    let backup = try LedgerBackup.exportJSON(backupFixture())
    let invalid = String(decoding: backup, as: UTF8.self)
        .replacingOccurrences(of: "\"monthStartDay\" : 25", with: "\"monthStartDay\" : 29")
    let cases: [(Data, LedgerBackupError)] = [
        (Data("{".utf8), .unreadable),
        (Data(#"{"schemaVersion":0}"#.utf8), .unsupportedVersion(0)),
        (Data(#"{"schemaVersion":4}"#.utf8), .unsupportedVersion(4)),
        (Data(invalid.utf8), .invalidLedger("Choose a month start day between 1 and 28."))
    ]
    for (data, error) in cases {
        #expect(throws: error) { try LedgerBackup.restore(data: data, into: session) }
        #expect(session.ledger == original)
        #expect(try Data(contentsOf: url) == bytes)
    }
    try LedgerBackup.restore(data: backup, into: session)
    #expect(try LedgerBackup.parseJSON(backup) == session.ledger)
    #expect(try LocalPurchaseStore(url: url).load() == session.ledger)
}

@Test func csvNewestFirstWithQuotedFieldsAndFX() {
    let csv = LedgerBackup.exportCSV(backupFixture())
    let header = "date,kind,title,category,account,currency,amount,original_currency,original_amount,exchange_rate,destination_account,destination_amount,net_cost,tags"
    let transfer = "2025-01-02,transfer,\"Top\rup\",Transfer,\"Bank, Main\",USD,25.50,,,0.8,Travel (EUR),20.40,,"
    let expense = "2025-01-01,expense,\"Cafe, \"\"table\"\"\n2\",Trips/Meals,\"Bank, Main\",USD,100.00,EUR,80.00,1.25,,,74.50,work;trip"
    #expect(csv == [header, transfer, expense, ""].joined(separator: "\r\n"))
}
