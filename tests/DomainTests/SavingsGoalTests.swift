@testable import Domain
import Foundation
import Testing

@Test func cashFlowBalanceComputesAllPurchaseAndRepaymentFlows() {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000, currencyCode: "USD")
    let wallet = Account(name: "Wallet", kind: .wallet, openingBalance: 10_000, currencyCode: "USD")
    let share = Share(name: "Alex", amount: 4_000)
    let repayment = Repayment(shareID: share.id, accountID: wallet.id, amount: 4_000, date: .now)
    let expense = Purchase(kind: .expense, title: "Dinner", category: "Food", accountID: bank.id,
                           total: 10_000, date: .now, shares: [share], repayments: [repayment])
    let income = Purchase(kind: .income, title: "Bonus", category: "Salary", accountID: bank.id,
                          total: 25_000, date: .now)
    let transfer = Purchase(kind: .transfer, title: "Move", category: "Transfer", accountID: bank.id,
                            destinationAccountID: wallet.id, total: 15_000, date: .now)
    let ledger = Ledger(accounts: [bank, wallet], purchases: [expense, income, transfer])

    // Bank: 100_000 - 10_000 + 25_000 - 15_000 = 100_000
    #expect(ledger.cashFlowBalance(for: bank.id) == 100_000)
    // Wallet: 10_000 + 4_000 + 15_000 = 29_000
    #expect(ledger.cashFlowBalance(for: wallet.id) == 29_000)
    #expect(ledger.cashFlowBalance(for: UUID()) == 0)
}

@Test func savingsGoalValidateEnforcesAllFieldBounds() throws {
    let valid = SavingsGoal(name: "Emergency", targetCents: 100_000)
    try valid.validate()

    let accountID = UUID()
    let duplicateEventID = UUID()
    let invalidGoals: [SavingsGoal] = [
        SavingsGoal(name: "   ", targetCents: 10_000),
        SavingsGoal(name: "No Icon", icon: " ", targetCents: 10_000),
        SavingsGoal(name: "No Color", colorName: "", targetCents: 10_000),
        SavingsGoal(name: "Bad Currency", currencyCode: "ZZZ", targetCents: 10_000),
        SavingsGoal(name: "Zero Target", targetCents: 0),
        SavingsGoal(name: "Negative Target", targetCents: -500),
        SavingsGoal(name: "Huge Target", targetCents: 1_000_000_000_001),
        SavingsGoal(name: "Bad Target Date", targetCents: 10_000, targetDate: Date(timeIntervalSinceReferenceDate: .nan)),
        SavingsGoal(name: "Bad Close Date", targetCents: 10_000, closedAt: Date(timeIntervalSinceReferenceDate: .infinity)),
        SavingsGoal(name: "Closed With Alloc", targetCents: 10_000, status: .completed,
                    allocations: [GoalAllocation(accountID: accountID, reservedCents: 500)]),
        SavingsGoal(name: "Duplicate Alloc", targetCents: 10_000,
                    allocations: [
                        GoalAllocation(accountID: accountID, reservedCents: 500),
                        GoalAllocation(accountID: accountID, reservedCents: 500)
                    ]),
        SavingsGoal(name: "Zero Alloc", targetCents: 10_000,
                    allocations: [GoalAllocation(accountID: accountID, reservedCents: 0)]),
        SavingsGoal(name: "Duplicate Event ID", targetCents: 10_000, events: [
            GoalEvent(id: duplicateEventID, kind: .topUp, accountID: accountID, amount: 100),
            GoalEvent(id: duplicateEventID, kind: .topUp, accountID: accountID, amount: 200)
        ]),
        SavingsGoal(name: "Zero TopUp", targetCents: 10_000, events: [
            GoalEvent(kind: .topUp, accountID: accountID, amount: 0)
        ]),
        SavingsGoal(name: "Missing Account TopUp", targetCents: 10_000, events: [
            GoalEvent(kind: .topUp, accountID: nil, amount: 100)
        ]),
        SavingsGoal(name: "TopUp With Released", targetCents: 10_000, events: [
            GoalEvent(kind: .topUp, accountID: accountID, amount: 100,
                      releasedAllocations: [GoalAllocation(accountID: accountID, reservedCents: 100)])
        ]),
        SavingsGoal(name: "Consolidate Missing Dest", targetCents: 10_000, status: .completed, events: [
            GoalEvent(kind: .closeConsolidate, accountID: nil, amount: 100)
        ])
    ]

    for goal in invalidGoals {
        #expect(throws: LedgerError.self) { try goal.validate() }
    }
}

@Test func liquidOnlyFundingCurrencyLockAndAccountKindLock() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000, currencyCode: "USD")
    let savings = Account(name: "Savings", kind: .savings, openingBalance: 30_000, currencyCode: "USD")
    let card = Account(name: "Card", kind: .creditCard, openingBalance: 20_000, currencyCode: "USD")
    let loan = Account(name: "Loan", kind: .loan, openingBalance: 20_000, currencyCode: "USD")
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 20_000, currencyCode: "USD")
    let sgdBank = Account(name: "SGD Bank", kind: .bank, openingBalance: 50_000, currencyCode: "SGD")
    var ledger = Ledger(accounts: [bank, savings, card, loan, fund, sgdBank], currencyCode: "USD")

    let goal = SavingsGoal(name: "Japan Trip", currencyCode: "USD", targetCents: 40_000)
    try ledger.saveSavingsGoal(goal)

    // Non-liquid & wrong-currency accounts are rejected
    for invalidAccount in [card, loan, fund, sgdBank] {
        #expect(throws: LedgerError.self) {
            try ledger.topUpSavingsGoal(goalID: goal.id, accountID: invalidAccount.id, amount: 5_000)
        }
    }

    // Over-available top-up is rejected
    #expect(throws: LedgerError.self) {
        try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 50_001)
    }

    // Multi-account liquid top-up past target succeeds (over-target tracking)
    try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 30_000)
    try ledger.topUpSavingsGoal(goalID: goal.id, accountID: savings.id, amount: 20_000)
    let updatedGoal = try #require(ledger.savingsGoals.first)
    #expect(updatedGoal.savedCents == 50_000)
    #expect(updatedGoal.isGoalReached == true)
    #expect(updatedGoal.remainingCents == 0)
    #expect(updatedGoal.excessCents == 10_000)
    #expect(ledger.reservedAmount(for: bank.id) == 30_000)
    #expect(ledger.reservedAmount(for: savings.id) == 20_000)

    // hasActivity(for:) includes savingsGoals -> currency cannot change
    #expect(ledger.hasActivity(for: bank.id) == true)
    var changedCurrency = ledger.accounts[0]
    changedCurrency.currencyCode = "SGD"
    #expect(throws: LedgerError.self) { try ledger.save(changedCurrency) }

    // Account.kind cannot transition away from isLiquid while reserved > 0
    for nonLiquid in [AccountKind.investment, .creditCard, .loan] {
        var nonLiquidEdit = ledger.accounts[0]
        nonLiquidEdit.kind = nonLiquid
        #expect(throws: LedgerError.self) { try ledger.save(nonLiquidEdit) }
    }

    // Transitioning to another liquid kind succeeds while reserved > 0
    var stillLiquid = ledger.accounts[0]
    stillLiquid.kind = .wallet
    try ledger.save(stillLiquid)
    #expect(ledger.accounts[0].kind == .wallet)

    // Shrinking openingBalance below reserved throws
    var shrunkOpening = ledger.accounts[0]
    shrunkOpening.openingBalance = 29_999
    #expect(throws: LedgerError.self) { try ledger.save(shrunkOpening) }

    // Archive and delete are blocked while reserved > 0
    #expect(ledger.canArchiveAccount(id: bank.id) == false)
    #expect(ledger.canDeleteAccount(id: bank.id) == false)
    #expect(throws: LedgerError.self) { try ledger.setAccountArchived(true, id: bank.id) }
    #expect(throws: LedgerError.self) { try ledger.deleteAccount(id: bank.id) }
}

@Test func reservedNeverExceedsMaxZeroBalanceAcrossAllMutations() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 10_000)
    let card = Account(name: "Card", kind: .creditCard)
    var ledger = Ledger(accounts: [bank, card])

    let income = Purchase(kind: .income, title: "Pay", category: "Salary", accountID: bank.id, total: 40_000, date: .now)
    try ledger.save(income)

    let share = Share(name: "Sam", amount: 10_000)
    let dinner = Purchase(kind: .expense, title: "Dinner", category: "Food", accountID: card.id,
                          total: 20_000, date: .now, shares: [share])
    try ledger.save(dinner)
    let repayment = Repayment(shareID: share.id, accountID: bank.id, amount: 10_000, date: .now)
    try ledger.record(repayment, for: dinner.id)
    // Bank balance = 10_000 + 40_000 + 10_000 = 60_000

    let goal = SavingsGoal(name: "Reserve", targetCents: 100_000)
    try ledger.saveSavingsGoal(goal)
    try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 55_000)

    // Spending 6_000 leaves 54_000 < 55_000 reserved -> rejected
    let expense = Purchase(kind: .expense, title: "Rent", category: "Housing", accountID: bank.id, total: 6_000, date: .now)
    #expect(throws: LedgerError.self) { try ledger.save(expense) }

    // Deleting the income leaves 20_000 < 55_000 -> rejected
    #expect(throws: LedgerError.self) { try ledger.deletePurchase(id: income.id) }

    // Undoing repayment leaves 50_000 < 55_000 -> rejected
    #expect(throws: LedgerError.self) { try ledger.undo(repaymentID: repayment.id, for: dinner.id) }

    // Direct Ledger.validate() catches unbacked reserves
    let brokenGoal = SavingsGoal(
        name: "Broken",
        targetCents: 50_000,
        allocations: [GoalAllocation(accountID: bank.id, reservedCents: 10_001)]
    )
    let invalidLedger = Ledger(accounts: [bank], savingsGoals: [brokenGoal])
    #expect(throws: LedgerError.self) { try invalidLedger.validate() }
}

@Test func closeRespectiveVsConsolidateAndHistoricalAccountArchivalValidity() throws {
    let bankA = Account(name: "Bank A", kind: .bank, openingBalance: 50_000, currencyCode: "USD")
    let bankB = Account(name: "Bank B", kind: .savings, openingBalance: 30_000, currencyCode: "USD")
    let card = Account(name: "Card", kind: .creditCard, openingBalance: -40_000, currencyCode: "USD")
    var ledger = Ledger(accounts: [bankA, bankB, card], currencyCode: "USD")

    // 1. Close to respective accounts (zero transfers, real balances unchanged)
    let goal1 = SavingsGoal(name: "Emergency", currencyCode: "USD", targetCents: 20_000)
    try ledger.saveSavingsGoal(goal1)
    try ledger.topUpSavingsGoal(goalID: goal1.id, accountID: bankA.id, amount: 15_000)
    try ledger.topUpSavingsGoal(goalID: goal1.id, accountID: bankB.id, amount: 10_000)

    try ledger.closeSavingsGoalToRespectiveAccounts(id: goal1.id)
    #expect(ledger.purchases.isEmpty)
    #expect(ledger.cashFlowBalance(for: bankA.id) == 50_000)
    #expect(ledger.cashFlowBalance(for: bankB.id) == 30_000)
    #expect(ledger.reservedAmount(for: bankA.id) == 0)
    #expect(ledger.reservedAmount(for: bankB.id) == 0)
    let closed1 = try #require(ledger.savingsGoals.first(where: { $0.id == goal1.id }))
    #expect(closed1.status == .completed)
    #expect(closed1.finalSavedCents == 25_000)
    #expect(closed1.allocations.isEmpty)
    let closeEvent1 = try #require(closed1.events.last)
    #expect(closeEvent1.kind == .closeRelease)
    #expect(closeEvent1.releasedAllocations.count == 2)

    // 2. Close to single account (allowing non-liquid same-currency credit card!)
    let goal2 = SavingsGoal(name: "Card Payoff", currencyCode: "USD", targetCents: 40_000)
    try ledger.saveSavingsGoal(goal2)
    try ledger.topUpSavingsGoal(goalID: goal2.id, accountID: bankA.id, amount: 15_000)
    try ledger.topUpSavingsGoal(goalID: goal2.id, accountID: bankB.id, amount: 10_000)

    let transfers = try ledger.closeSavingsGoalToSingleAccount(id: goal2.id, destinationAccountID: card.id)
    #expect(transfers.count == 2)
    #expect(ledger.cashFlowBalance(for: bankA.id) == 35_000)
    #expect(ledger.cashFlowBalance(for: bankB.id) == 20_000)
    #expect(ledger.cashFlowBalance(for: card.id) == -15_000)
    let closed2 = try #require(ledger.savingsGoals.first(where: { $0.id == goal2.id }))
    #expect(closed2.status == .cancelled)
    #expect(closed2.finalSavedCents == 25_000)
    let closeEvent2 = try #require(closed2.events.last)
    #expect(closeEvent2.kind == .closeConsolidate)
    #expect(closeEvent2.accountID == card.id)
    #expect(closeEvent2.releasedAllocations.count == 2)

    // Archiving AND soft-deleting Bank B after goals are closed must keep Ledger.validate() passing!
    try ledger.setAccountArchived(true, id: bankB.id)
    try ledger.validate()
    try ledger.deleteAccount(id: bankB.id)
    try ledger.validate()
    // Historical activity still locks currency on Bank A
    #expect(ledger.hasActivity(for: bankA.id) == true)
}

@Test func deleteGoalMovementEnforcesPerAccountAllocationAndChronologicalReplay() throws {
    let bankA = Account(name: "Bank A", kind: .bank, openingBalance: 100_000)
    let bankB = Account(name: "Bank B", kind: .savings, openingBalance: 100_000)
    var ledger = Ledger(accounts: [bankA, bankB])

    let goal = SavingsGoal(name: "Laptop", targetCents: 200_000)
    try ledger.saveSavingsGoal(goal)

    let t1 = Date(timeIntervalSince1970: 1_700_000_000)
    let t2 = t1.addingTimeInterval(3_600)
    let t3 = t2.addingTimeInterval(3_600)

    // Sequence on Bank A: +$500 (t1), -$500 (t2), +$500 (t3) -> live allocation is $500
    let topUp1 = try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bankA.id, amount: 50_000, date: t1)
    let withdraw1 = try ledger.withdrawFromSavingsGoal(goalID: goal.id, accountID: bankA.id, amount: 50_000, date: t2)
    let topUp2 = try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bankA.id, amount: 50_000, date: t3)
    // Also add $500 from Bank B so total goal saved is $1000
    _ = try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bankB.id, amount: 50_000, date: t1)

    // Deleting topUp1 (+500 at t1) MUST be rejected because replay hits 0 - 500 = -500 at t2!
    #expect(throws: LedgerError.self) {
        try ledger.deleteGoalMovement(goalID: goal.id, eventID: topUp1.id)
    }

    // Deleting topUp2 (+500 at t3) succeeds cleanly (replay: +500 at t1, -500 at t2 -> 0)
    try ledger.deleteGoalMovement(goalID: goal.id, eventID: topUp2.id)
    #expect(ledger.reservedAmount(for: bankA.id) == 0)
    #expect(ledger.reservedAmount(for: bankB.id) == 50_000)

    // Now deleting topUp1 ALSO fails per-account allocation check (Bank A has 0 < 50_000 even though Bank B has 50_000)
    #expect(throws: LedgerError.self) {
        try ledger.deleteGoalMovement(goalID: goal.id, eventID: topUp1.id)
    }

    // Spending $600 from Bank A leaves $400 available -> undoing withdraw1 ($500) must fail
    try ledger.save(Purchase(kind: .expense, title: "Bill", category: "Bills", accountID: bankA.id, total: 60_000, date: t3))
    #expect(throws: LedgerError.self) {
        try ledger.deleteGoalMovement(goalID: goal.id, eventID: withdraw1.id)
    }

    // Adding $200 income restores $600 available -> undoing withdraw1 ($500) succeeds!
    try ledger.save(Purchase(kind: .income, title: "Refund", category: "Other", accountID: bankA.id, total: 20_000, date: t3))
    try ledger.deleteGoalMovement(goalID: goal.id, eventID: withdraw1.id)
    #expect(ledger.reservedAmount(for: bankA.id) == 50_000)
    try ledger.validate()
}

@Test func clearTransactionsResetsActiveGoalsRemovesClosedGoalsAndStaysValid() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 0)
    var ledger = Ledger(accounts: [bank])

    try ledger.save(Purchase(kind: .income, title: "Salary", category: "Salary", accountID: bank.id, total: 50_000, date: .now))

    let activeGoal = SavingsGoal(name: "Active Pot", targetCents: 30_000)
    let closedGoal = SavingsGoal(name: "Old Pot", targetCents: 10_000)
    try ledger.saveSavingsGoal(activeGoal)
    try ledger.saveSavingsGoal(closedGoal)
    try ledger.topUpSavingsGoal(goalID: activeGoal.id, accountID: bank.id, amount: 25_000)
    try ledger.topUpSavingsGoal(goalID: closedGoal.id, accountID: bank.id, amount: 10_000)
    try ledger.closeSavingsGoalToRespectiveAccounts(id: closedGoal.id)

    ledger.clearTransactions()
    try ledger.validate()

    #expect(ledger.purchases.isEmpty)
    #expect(ledger.savingsGoals.count == 1)
    let preserved = try #require(ledger.savingsGoals.first)
    #expect(preserved.id == activeGoal.id)
    #expect(preserved.name == "Active Pot")
    #expect(preserved.allocations.isEmpty)
    #expect(preserved.events.isEmpty)
    #expect(preserved.finalSavedCents == 0)
    #expect(ledger.reservedAmount(for: bank.id) == 0)
}

@Test func ledgerDecodesWithoutSavingsGoalsKeyAndRoundTripsGoals() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 40_000)
    var ledger = Ledger(accounts: [bank])
    let goal = SavingsGoal(name: "Travel", targetCents: 20_000)
    try ledger.saveSavingsGoal(goal)
    try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 12_000, note: "First save")
    try ledger.closeSavingsGoalToRespectiveAccounts(id: goal.id)

    let encoded = try JSONEncoder().encode(ledger)
    let decoded = try JSONDecoder().decode(Ledger.self, from: encoded)
    #expect(decoded == ledger)
    try decoded.validate()

    // Legacy JSON without savingsGoals decodes cleanly with empty array
    var jsonObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    jsonObject.removeValue(forKey: "savingsGoals")
    let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)
    let legacyLedger = try JSONDecoder().decode(Ledger.self, from: legacyData)
    #expect(legacyLedger.savingsGoals.isEmpty)
}

@Test func withdrawBeforeTopUpRejectedAndOverspendReleaseClampsPastFutureTopUp() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 60_000)
    var ledger = Ledger(accounts: [bank])
    let goal = SavingsGoal(name: "Trip", targetCents: 100_000)
    try ledger.saveSavingsGoal(goal)

    let day14 = Date(timeIntervalSince1970: 1_760_000_000)
    let day15 = day14.addingTimeInterval(86_400)
    let day20 = day14.addingTimeInterval(6 * 86_400)

    try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 50_000, date: day15)
    #expect(throws: LedgerError.self) {
        try ledger.withdrawFromSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 10_000, date: day14)
    }

    // Future-dated top-up must not deadlock Overspend Guard or Close at an earlier date.
    try ledger.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 10_000, date: day20)
    let purchase = Purchase(kind: .expense, title: "Laptop", category: "Tech", accountID: bank.id, total: 20_000, date: day15)
    try ledger.releaseReservesAndSavePurchase(
        purchase,
        releases: [(goalID: goal.id, accountID: bank.id, amount: 20_000)],
        date: day15
    )
    let updatedGoal = try #require(ledger.savingsGoals.first)
    let releaseEvent = try #require(updatedGoal.events.last)
    #expect(releaseEvent.kind == .withdraw)
    #expect(releaseEvent.date > day20)
    try ledger.closeSavingsGoalToRespectiveAccounts(id: goal.id, date: day15)
    let closedGoal = try #require(ledger.savingsGoals.first)
    #expect(try #require(closedGoal.closedAt) > releaseEvent.date)
    try ledger.validate()
}
