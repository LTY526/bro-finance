import Application
import Domain
import Foundation
import Testing
@testable import BroFinance

@Test func accountActivityAndSummarySurfaceGoalMovementsReservedAndAvailable() throws {
    let bank = Account(name: "CIMB", kind: .bank, openingBalance: 80_000)
    let card = Account(name: "Visa", kind: .creditCard, openingBalance: -10_000)
    let t1 = Date(timeIntervalSince1970: 1_700_000_000)
    let t2 = t1.addingTimeInterval(600)

    let dinner = Purchase(kind: .expense, title: "Dinner", category: "Food", accountID: bank.id, total: 5_000, date: t1)
    let goal = SavingsGoal(
        name: "Japan Trip",
        icon: "airplane",
        colorName: "teal",
        currencyCode: "USD",
        targetCents: 50_000,
        allocations: [GoalAllocation(accountID: bank.id, reservedCents: 20_000)],
        events: [GoalEvent(kind: .topUp, accountID: bank.id, amount: 20_000, date: t2, note: "Bonus save")]
    )
    let ledger = Ledger(accounts: [bank, card], purchases: [dinner], savingsGoals: [goal])

    // AccountSummary keeps Net Worth unchanged, exposes Reserved, and reduces Available
    let summary = AccountSummary(ledger)
    #expect(summary.net == 65_000)       // 75_000 bank - 10_000 card
    #expect(summary.reserved == 20_000)
    #expect(summary.available == 55_000) // 75_000 - 20_000
    #expect(summary.debt == 10_000)

    let bankSummary = try #require(summary.balances.first(where: { $0.id == bank.id }))
    #expect(bankSummary.balance == 75_000)
    #expect(bankSummary.reserved == 20_000)
    #expect(bankSummary.available == 55_000)

    // AccountActivity includes GoalMovement sorted chronologically and searchable
    let history = AccountActivity.history(for: bank.id, in: ledger)
    #expect(history.count == 2)
    #expect(history[0].goalMovement?.routeTitle == "CIMB → Japan Trip")
    #expect(history[0].goalMovement?.kind == .goalReserve)
    #expect(history[1].title == "Dinner")

    #expect(AccountActivity.history(for: bank.id, in: ledger, search: "Japan").count == 1)
    #expect(AccountActivity.history(for: bank.id, in: ledger, search: "pot").count == 1)
}
