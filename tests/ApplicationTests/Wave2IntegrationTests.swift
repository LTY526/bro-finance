import Application
import Domain
import Foundation
import Testing

private final class Wave2MemoryStore: PurchaseStore {
    var data = Ledger()
    func load() -> Ledger { data }
    func save(_ ledger: Ledger) throws { data = ledger }
}

@Test func wave2CrossFeatureBalancesReservesValuationsAndReceipts() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let voo = Account(name: "VOO", kind: .investment, openingBalance: 200_000)
    let session = try LedgerSession(store: Wave2MemoryStore(), initial: Ledger(accounts: [bank, voo]))

    let t0 = Date(timeIntervalSince1970: 1_750_000_000)
    let t1 = Date(timeIntervalSince1970: 1_750_100_000)
    let t2 = Date(timeIntervalSince1970: 1_750_200_000)

    // 1. Reserve $600 in a savings goal backed by Bank ($400 available).
    let goal = SavingsGoal(name: "Japan Trip", targetCents: 100_000)
    try session.saveSavingsGoal(goal)
    try session.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 60_000, date: t0)

    // 2. Record an investment valuation gain of +$250 on VOO (balance = $2,250).
    let valuation = InvestmentValuation(
        accountID: voo.id,
        valueCents: 225_000,
        date: t0
    )
    try session.saveInvestmentValuation(valuation)
    #expect(session.ledger.balance(for: bank.id) == 100_000)
    #expect(session.ledger.availableBalance(for: bank.id) == 40_000)
    #expect(session.ledger.balance(for: voo.id) == 225_000)
    #expect(session.ledger.availableBalance(for: voo.id) == 225_000)

    // 3. Transfer $700 from Bank -> VOO with a receipt attached: exceeds Bank's $400 available by $300.
    let receipt = ReceiptAttachment(
        relativePath: "Receipts/2026/12/wire-confirm.pdf",
        fileName: "wire-confirm.pdf",
        mimeType: "application/pdf",
        byteSize: 24_576,
        createdAt: t1
    )
    let transfer = Purchase(
        kind: .transfer,
        title: "Invest into VOO",
        category: "Transfer",
        accountID: bank.id,
        destinationAccountID: voo.id,
        total: 70_000,
        date: t1,
        receipts: [receipt]
    )
    let shortfalls = session.ledger.overspendShortfalls(saving: transfer)
    #expect(shortfalls.count == 1)
    #expect(shortfalls[0].accountID == bank.id)
    #expect(shortfalls[0].shortfallCents == 30_000)

    // 4. Release $300 from Japan Trip and save the transfer + receipt atomically.
    try session.releaseReservesAndSavePurchase(
        transfer,
        releases: [(goalID: goal.id, accountID: bank.id, amount: 30_000)],
        date: t1
    )
    #expect(session.ledger.balance(for: bank.id) == 30_000)
    #expect(session.ledger.reservedAmount(for: bank.id) == 30_000)
    #expect(session.ledger.availableBalance(for: bank.id) == 0)
    #expect(session.ledger.balance(for: voo.id) == 295_000) // 200k opening + 25k gain + 70k transfer
    let savedTransfer = try #require(session.ledger.purchases.first(where: { $0.id == transfer.id }))
    #expect(savedTransfer.receipts == [receipt])

    // 5. Account.kind locks apply to both Bank (reserved > 0) and VOO (has valuations).
    var bankAsInvestment = try #require(session.ledger.accounts.first(where: { $0.id == bank.id }))
    bankAsInvestment.kind = .investment
    #expect(throws: LedgerError.self) {
        try session.saveAccount(bankAsInvestment)
    }

    var vooAsBank = try #require(session.ledger.accounts.first(where: { $0.id == voo.id }))
    vooAsBank.kind = .bank
    #expect(throws: LedgerError.self) {
        try session.saveAccount(vooAsBank)
    }

    // 6. hasActivity(for:) is true for both accounts; also verify closed goal + clearTransactions().
    let closedGoal = SavingsGoal(name: "Headphones", targetCents: 20_000)
    try session.saveSavingsGoal(closedGoal)
    try session.closeSavingsGoalToRespectiveAccounts(id: closedGoal.id, status: .completed, date: t2)

    #expect(session.ledger.hasActivity(for: bank.id))
    #expect(session.ledger.hasActivity(for: voo.id))

    try session.clearTransactions()
    #expect(session.ledger.purchases.isEmpty)
    #expect(session.ledger.investmentValuations.isEmpty)
    #expect(session.ledger.activeSavingsGoals.count == 1)
    #expect(session.ledger.activeSavingsGoals[0].id == goal.id)
    #expect(session.ledger.activeSavingsGoals[0].allocations.isEmpty)
    #expect(session.ledger.activeSavingsGoals[0].events.isEmpty)
    #expect(session.ledger.closedSavingsGoals.isEmpty)
    #expect(!session.ledger.hasActivity(for: bank.id))
    #expect(!session.ledger.hasActivity(for: voo.id))

    // 7. Reusing retired valuation or closed goal IDs is blocked as staleEdit.
    #expect(throws: LedgerError.staleEdit) {
        try session.saveInvestmentValuation(valuation)
    }
    try session.ledger.validate()
}

@Test func wave2V1LedgerJSONDecodesCleanlyWithEmptyGoalsValuationsAndReceipts() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000)
    let purchase = Purchase(
        kind: .expense,
        title: "Coffee",
        category: "Food",
        accountID: bank.id,
        total: 550,
        date: Date(timeIntervalSince1970: 1_750_000_000)
    )
    let ledger = Ledger(accounts: [bank], purchases: [purchase])
    let data = try JSONEncoder().encode(ledger)
    var json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    json.removeValue(forKey: "savingsGoals")
    json.removeValue(forKey: "investmentValuations")
    if var purchases = json["purchases"] as? [[String: Any]], !purchases.isEmpty {
        purchases[0].removeValue(forKey: "receipts")
        json["purchases"] = purchases
    }
    let v1Data = try JSONSerialization.data(withJSONObject: json)
    let decoded = try JSONDecoder().decode(Ledger.self, from: v1Data)
    try decoded.validate()
    #expect(decoded.savingsGoals.isEmpty)
    #expect(decoded.investmentValuations.isEmpty)
    #expect(decoded.purchases.count == 1)
    #expect(decoded.purchases[0].receipts.isEmpty)
}
