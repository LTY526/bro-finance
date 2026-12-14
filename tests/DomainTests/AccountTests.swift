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
