import Domain
import Foundation
import Testing

@Test func accountKindsClassifyLiquidityAndLiabilities() {
    #expect(AccountKind.allCases.filter(\.isLiquid) == [.bank, .wallet, .cash, .savings])
    #expect(AccountKind.allCases.filter(\.isLiability) == [.creditCard, .loan])
    #expect(!AccountKind.investment.isLiquid && !AccountKind.investment.isLiability)
}

@Test func accountMetadataAndVisibilityRoundTrip() throws {
    var savings = Account(name: "Savings", kind: .savings, institution: " DBS ", last4: " A123\n")
    #expect(savings.institution == "DBS")
    #expect(savings.last4 == "A123")
    #expect(!savings.isArchived && !savings.isDeleted)
    let loan = Account(name: "Loan", kind: .loan, isArchived: true)
    let removed = Account(name: "Old", kind: .investment, isDeleted: true, isArchived: true)
    let ledger = Ledger(accounts: [savings, loan, removed])
    #expect(ledger.visibleAccounts == [savings, loan])
    #expect(ledger.archivedAccounts == [loan])
    #expect(ledger.activeAccounts == [savings])
    #expect(!ledger.canArchiveAccount(id: savings.id))
    #expect(!ledger.canDeleteAccount(id: savings.id))
    #expect(ledger.canDeleteAccount(id: loan.id))
    #expect(!ledger.canDeleteAccount(id: removed.id))
    #expect(!ledger.canArchiveAccount(id: loan.id))
    let data = try JSONEncoder().encode(ledger)
    #expect(try JSONDecoder().decode(Ledger.self, from: data) == ledger)
    savings.institution = "  "
    savings.last4 = "\n"
    #expect(savings.institution == nil && savings.last4 == nil)
}

@Test func accountOpenedAtDefaultsToNilDecodesLegacyJSONAndValidatesFiniteDate() throws {
    let fresh = Account(name: "Checking", kind: .bank, openingBalance: 5_000)
    #expect(fresh.openedAt == nil)

    let openedDate = Date(timeIntervalSince1970: 1_735_689_600)
    let dated = Account(
        name: "Brokerage",
        kind: .investment,
        openingBalance: 100_000,
        displayAtShortcut: false,
        openedAt: openedDate
    )
    #expect(dated.openedAt == openedDate)
    #expect(dated.displayAtShortcut == false)

    let encoded = try JSONEncoder().encode(dated)
    let decoded = try JSONDecoder().decode(Account.self, from: encoded)
    #expect(decoded == dated)
    #expect(decoded.openedAt == openedDate)
    #expect(decoded.displayAtShortcut == false)

    // Legacy v1/v2 account JSON without `openedAt` or `displayAtShortcut` decodes cleanly to defaults.
    let legacyJSON = """
    {
        "id": "\(UUID().uuidString)",
        "name": "Legacy Bank",
        "kind": "bank",
        "openingBalance": 12000,
        "currencyCode": "USD",
        "isDeleted": false,
        "isArchived": false
    }
    """
    let legacyAccount = try JSONDecoder().decode(Account.self, from: Data(legacyJSON.utf8))
    #expect(legacyAccount.name == "Legacy Bank")
    #expect(legacyAccount.openingBalance == 12_000)
    #expect(legacyAccount.openedAt == nil)
    #expect(legacyAccount.displayAtShortcut == true)

    // Non-finite openedAt is rejected by Ledger.validate().
    let bad = Account(name: "Bad", kind: .bank, openedAt: Date(timeIntervalSinceReferenceDate: .infinity))
    #expect(throws: LedgerError.self) {
        try Ledger(accounts: [bad]).validate()
    }
}
