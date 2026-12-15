import Application
import Domain
import Foundation
import Testing

private final class GoalMemoryStore: PurchaseStore {
    enum Failure: Error { case diskFull }
    var data = Ledger()
    var fail = false

    func load() -> Ledger { data }
    func save(_ ledger: Ledger) throws {
        if fail { throw Failure.diskFull }
        data = ledger
    }
}

@Test func availableBalanceAndOverspendShortfallsCoverAllAffectedAccountsOnCreateAndEdit() throws {
    let bankA = Account(name: "Bank A", kind: .bank, openingBalance: 50_000)
    let bankB = Account(name: "Bank B", kind: .savings, openingBalance: 10_000)
    let session = try LedgerSession(store: GoalMemoryStore(), initial: Ledger(accounts: [bankA, bankB]))

    let goalA = SavingsGoal(name: "Emergency", targetCents: 40_000)
    let goalB = SavingsGoal(name: "Trip", targetCents: 40_000)
    try session.saveSavingsGoal(goalA)
    try session.saveSavingsGoal(goalB)
    try session.topUpSavingsGoal(goalID: goalA.id, accountID: bankA.id, amount: 40_000)

    #expect(session.ledger.availableBalance(for: bankA.id) == 10_000)
    #expect(session.ledger.balance(for: bankA.id) == 50_000)

    // 1. Expense driving balance below reserved (still positive): shortfall = reserved - balanceAfter
    let expense = Purchase(kind: .expense, title: "Flights", category: "Travel", accountID: bankA.id, total: 25_000, date: .now)
    #expect(session.ledger.projectedAvailableAfterSaving(expense, accountID: bankA.id) == -15_000)
    let expShortfalls = session.ledger.overspendShortfalls(saving: expense)
    #expect(expShortfalls.count == 1)
    #expect(expShortfalls[0].accountID == bankA.id)
    #expect(expShortfalls[0].shortfallCents == 15_000)

    // 2. Expense driving balance negative: shortfall caps at total reserved (40_000)
    let hugeExpense = Purchase(kind: .expense, title: "Car", category: "Other", accountID: bankA.id, total: 70_000, date: .now)
    let hugeShortfalls = session.ledger.overspendShortfalls(saving: hugeExpense)
    #expect(hugeShortfalls.count == 1)
    #expect(hugeShortfalls[0].balanceAfter == -20_000)
    #expect(hugeShortfalls[0].shortfallCents == 40_000)

    // 3. Editing an existing income downward or moving it away from Bank B triggers shortfall on OLD account
    let paycheck = Purchase(kind: .income, title: "Salary", category: "Salary", accountID: bankB.id, total: 30_000, date: .now)
    try session.savePurchase(paycheck)
    try session.topUpSavingsGoal(goalID: goalB.id, accountID: bankB.id, amount: 35_000)
    // Bank B balance = 40_000, reserved = 35_000

    var movedIncome = try #require(session.ledger.purchases.first(where: { $0.id == paycheck.id }))
    movedIncome.accountID = bankA.id
    let editShortfalls = session.ledger.overspendShortfalls(saving: movedIncome)
    #expect(editShortfalls.count == 1)
    #expect(editShortfalls[0].accountID == bankB.id)
    #expect(editShortfalls[0].shortfallCents == 25_000)
}

@Test func atomicReleaseReservesAndSavePurchaseCommitsOrRollsBackCompletely() throws {
    let store = GoalMemoryStore()
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000)
    let session = try LedgerSession(store: store, initial: Ledger(accounts: [bank]))

    let goal1 = SavingsGoal(name: "Pot 1", targetCents: 30_000)
    let goal2 = SavingsGoal(name: "Pot 2", targetCents: 30_000)
    try session.saveSavingsGoal(goal1)
    try session.saveSavingsGoal(goal2)
    try session.topUpSavingsGoal(goalID: goal1.id, accountID: bank.id, amount: 25_000)
    try session.topUpSavingsGoal(goalID: goal2.id, accountID: bank.id, amount: 20_000)

    let expense = Purchase(kind: .expense, title: "Laptop", category: "Shopping", accountID: bank.id, total: 30_000, date: .now)
    let snapshotBefore = session.ledger

    // Insufficient release (only 20_000 instead of required 25_000) rolls back everything
    #expect(throws: LedgerError.self) {
        try session.releaseReservesAndSavePurchase(
            expense,
            accountID: bank.id,
            releases: [(goalID: goal1.id, amount: 20_000)]
        )
    }
    #expect(session.ledger == snapshotBefore)

    // Store write failure rolls back everything atomically
    store.fail = true
    #expect(throws: GoalMemoryStore.Failure.diskFull) {
        try session.releaseReservesAndSavePurchase(
            expense,
            accountID: bank.id,
            releases: [(goalID: goal1.id, amount: 15_000), (goalID: goal2.id, amount: 10_000)]
        )
    }
    #expect(session.ledger == snapshotBefore)
    store.fail = false

    // Exact release commits both pot withdrawals and the purchase in one atomic step
    try session.releaseReservesAndSavePurchase(
        expense,
        accountID: bank.id,
        releases: [(goalID: goal1.id, amount: 15_000), (goalID: goal2.id, amount: 10_000)]
    )
    #expect(session.ledger.balance(for: bank.id) == 20_000)
    #expect(session.ledger.reservedAmount(for: bank.id) == 20_000)
    #expect(session.ledger.availableBalance(for: bank.id) == 0)
    #expect(session.ledger.purchases.count == 1)
}

@Test func processAutoPostSchedulesIsolatesReserveBreachesWithoutBlockingOtherSchedules() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let dueDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))

    let bankA = Account(name: "Bank A", kind: .bank, openingBalance: 20_000)
    let bankB = Account(name: "Bank B", kind: .bank, openingBalance: 20_000)
    let session = try LedgerSession(store: GoalMemoryStore(), initial: Ledger(accounts: [bankA, bankB]))

    let goal = SavingsGoal(name: "Locked Pot", targetCents: 20_000)
    try session.saveSavingsGoal(goal)
    try session.topUpSavingsGoal(goalID: goal.id, accountID: bankA.id, amount: 18_000)

    let blockedSchedule = RecurringSchedule(
        kind: .expense, title: "Gym", category: "Health", accountID: bankA.id,
        amount: 5_000, cadence: .monthly, anchorDay: 10, nextDueDate: dueDate, autoPost: true
    )
    let okSchedule = RecurringSchedule(
        kind: .expense, title: "Music", category: "Entertainment", accountID: bankB.id,
        amount: 1_500, cadence: .monthly, anchorDay: 10, nextDueDate: dueDate, autoPost: true
    )
    try session.saveSchedule(blockedSchedule, calendar: calendar)
    try session.saveSchedule(okSchedule, calendar: calendar)

    let posted = try session.processAutoPostSchedules(asOf: dueDate, calendar: calendar)
    #expect(posted.map(\.title) == ["Music"])
    #expect(session.ledger.balance(for: bankB.id) == 18_500)
    #expect(session.ledger.balance(for: bankA.id) == 20_000)

    // Blocked schedule remains in DueQueue for manual confirmation / release
    let queue = session.ledger.dueQueue(asOf: dueDate, calendar: calendar)
    #expect(queue.dueNow.map(\.id) == [blockedSchedule.id])

    // Confirming with atomic reserve release posts the deferred schedule cleanly
    let postedBlocked = try session.releaseReservesAndPostDueOccurrence(
        scheduleID: blockedSchedule.id,
        occurrenceDate: dueDate,
        releases: [(goalID: goal.id, accountID: bankA.id, amount: 3_000)],
        date: dueDate,
        calendar: calendar
    )
    #expect(postedBlocked.title == "Gym")
    #expect(session.ledger.balance(for: bankA.id) == 15_000)
    #expect(session.ledger.reservedAmount(for: bankA.id) == 15_000)
}

@Test func goalMovementsRespectMonthCycleAndAreNeutralToSpendingIncomeAndBudgets() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let jan20 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 20, hour: 12)))
    let jan26 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 26, hour: 12)))

    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let budget = Budget(limit: 50_000)
    let session = try LedgerSession(
        store: GoalMemoryStore(),
        initial: Ledger(accounts: [bank], monthStartDay: 25, budgets: [budget])
    )

    let goal = SavingsGoal(name: "House", targetCents: 500_000)
    try session.saveSavingsGoal(goal)
    try session.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 30_000, date: jan20, note: "Jan save")
    try session.withdrawFromSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 5_000, date: jan26, note: "Adjust")

    // Month cycle starting on 25th splits Jan 20 vs Jan 26 into separate cycles
    let cycle1 = session.ledger.goalMovements(in: jan20, calendar: calendar)
    let cycle2 = session.ledger.goalMovements(in: jan26, calendar: calendar)
    #expect(cycle1.count == 1)
    #expect(cycle1[0].kind == .goalReserve)
    #expect(cycle1[0].routeTitle == "Bank → House")
    #expect(cycle2.count == 1)
    #expect(cycle2[0].kind == .goalRelease)
    #expect(cycle2[0].routeTitle == "House → Bank")

    // Zero distortion of balance, spending, income, budgets, categories, cash flow
    #expect(session.ledger.balance(for: bank.id) == 100_000)
    let summary = session.ledger.summary(in: jan20, calendar: calendar)
    #expect(summary.spent == 0)
    #expect(summary.income == 0)
    #expect(summary.paid == 0)
    let insights = session.ledger.monthlyInsights(in: jan20, asOf: jan20, calendar: calendar)
    #expect(insights.budgets.first?.spent == 0)
    #expect(insights.categories.isEmpty)
}

@Test func sessionRejectsBackdatedWithdrawalBeforeTopUpAndAllowsOverspendRelease() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000)
    let session = try LedgerSession(store: GoalMemoryStore(), initial: Ledger(accounts: [bank]))
    let goal = SavingsGoal(name: "Emergency", targetCents: 100_000)
    try session.saveSavingsGoal(goal)

    let yesterday = Date.now.addingTimeInterval(-86_400)
    let tomorrow = Date.now.addingTimeInterval(86_400)
    try session.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 40_000, date: tomorrow)

    #expect(throws: LedgerError.self) {
        try session.withdrawFromSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 5_000, date: yesterday)
    }

    let expense = Purchase(kind: .expense, title: "Repair", category: "Home", accountID: bank.id, total: 25_000, date: .now)
    try session.releaseReservesAndSavePurchase(
        expense,
        releases: [(goalID: goal.id, accountID: bank.id, amount: 15_000)],
        date: .now
    )
    #expect(session.ledger.reservedAmount(for: bank.id) == 25_000)
    #expect(session.ledger.availableBalance(for: bank.id) == 0)
}
