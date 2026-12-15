import Application
import Domain
import Foundation
import Testing

private final class OptimisticMemoryStore: PurchaseStore {
    enum Conflict: Error, Equatable {
        case staleRevision
    }

    var diskLedger: Ledger
    var diskRevision: Int = 0
    private var lastReadRevision: Int?

    init(_ initial: Ledger = Ledger()) {
        self.diskLedger = initial
    }

    func load() throws -> Ledger {
        lastReadRevision = diskRevision
        return diskLedger
    }

    func save(_ ledger: Ledger) throws {
        try ledger.validate()
        if let lastReadRevision, lastReadRevision != diskRevision {
            throw Conflict.staleRevision
        }
        diskLedger = ledger
        diskRevision += 1
        lastReadRevision = diskRevision
    }

    func writeExternally(_ mutate: (inout Ledger) throws -> Void) throws {
        var copy = diskLedger
        try mutate(&copy)
        try copy.validate()
        diskLedger = copy
        diskRevision += 1
    }
}

@Test func sessionReloadRefreshesLedgerAndRevisionAfterExternalWrite() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let store = OptimisticMemoryStore(Ledger(accounts: [bank]))
    let session = try LedgerSession(store: store)

    let shortcutExpense = Purchase(
        title: "Uncategorized",
        category: Purchase.uncategorizedCategory,
        accountID: bank.id,
        total: 1_250,
        date: .now,
        tags: ["shortcut"]
    )
    try store.writeExternally { ledger in
        var updated = ledger
        updated = Ledger(accounts: updated.accounts, purchases: [shortcutExpense])
        ledger = updated
    }

    // Without reload(), saving fails with stale revision conflict
    let manualExpense = Purchase(
        title: "Lunch",
        category: "Food/Lunch",
        accountID: bank.id,
        total: 1_500,
        date: .now
    )
    #expect(throws: OptimisticMemoryStore.Conflict.staleRevision) {
        try session.savePurchase(manualExpense)
    }

    // After reload(), session sees the background entry and subsequent commits succeed cleanly
    try session.reload()
    #expect(session.ledger.purchases.count == 1)
    #expect(session.ledger.purchases[0].id == shortcutExpense.id)

    try session.savePurchase(manualExpense)
    #expect(session.ledger.purchases.count == 2)
    #expect(session.ledger.balance(for: bank.id) == 97_250)
}

@Test func uncategorizedCountsTowardMonthlySpendingOverallBudgetBreakdownAndSearch() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 15, hour: 12)))

    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let overallBudget = Budget(category: nil, limit: 10_000)
    let foodBudget = Budget(category: "Food", limit: 5_000)
    let store = OptimisticMemoryStore(Ledger(accounts: [bank], budgets: [overallBudget, foodBudget]))
    let session = try LedgerSession(store: store)

    let quick = Purchase(
        kind: .expense,
        title: Purchase.uncategorizedCategory,
        category: Purchase.uncategorizedCategory,
        accountID: bank.id,
        total: 2_500,
        date: date,
        tags: ["shortcut"]
    )
    let food = Purchase(
        kind: .expense,
        title: "Ramen",
        category: "Food/Dinner",
        accountID: bank.id,
        total: 1_500,
        date: date
    )
    try session.savePurchase(quick)
    try session.savePurchase(food)

    // Spending summary includes Uncategorized
    let summary = session.ledger.summary(in: date, calendar: calendar)
    #expect(summary.spent == 4_000)
    #expect(summary.paid == 4_000)

    // Overall budget includes Uncategorized, while category budget only includes Food
    let budgets = session.ledger.budgetProgress(in: date, asOf: date, calendar: calendar)
    let overall = try #require(budgets.first(where: { $0.budget.category == nil }))
    let foodProgress = try #require(budgets.first(where: { $0.budget.category == "Food" }))
    #expect(overall.spent == 4_000)
    #expect(foodProgress.spent == 1_500)

    // Category breakdown includes an Uncategorized slice
    let breakdown = session.ledger.categoryBreakdown(in: date, calendar: calendar)
    let uncategorizedSlice = try #require(breakdown.first(where: { $0.parent == Purchase.uncategorizedCategory }))
    #expect(uncategorizedSlice.spent == 2_500)
    #expect(uncategorizedSlice.transactionCount == 1)

    // Search filters Uncategorized cleanly
    let filtered = session.ledger.searchTransactions(
        TransactionFilter(category: Purchase.uncategorizedCategory),
        calendar: calendar
    )
    #expect(filtered.purchases.map(\.id) == [quick.id])
    #expect(filtered.totalSpent == 2_500)

    // Recategorizing updates breakdown and clears it from Uncategorized filter
    var recategorized = try #require(session.ledger.purchases.first(where: { $0.id == quick.id }))
    recategorized.category = "Food/Coffee"
    recategorized.title = "Food/Coffee"
    try session.savePurchase(recategorized)

    let afterSearch = session.ledger.searchTransactions(
        TransactionFilter(category: Purchase.uncategorizedCategory),
        calendar: calendar
    )
    #expect(afterSearch.purchases.isEmpty)
    let afterFoodProgress = try #require(
        session.ledger.budgetProgress(in: date, asOf: date, calendar: calendar)
            .first(where: { $0.budget.category == "Food" })
    )
    #expect(afterFoodProgress.spent == 4_000)
}

@Test func sessionShortcutCommandsPersistAndAutoResetDefault() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let wallet = Account(name: "Wallet", kind: .wallet)
    let store = OptimisticMemoryStore(Ledger(accounts: [bank, wallet]))
    let session = try LedgerSession(store: store)

    try session.setDefaultShortcutAccount(bank.id)
    #expect(session.ledger.defaultShortcutAccountID == bank.id)

    try session.setAccountDisplayAtShortcut(false, id: bank.id)
    #expect(session.ledger.defaultShortcutAccountID == nil)
    #expect(session.ledger.shortcutVisibleAccounts == [wallet])
}
