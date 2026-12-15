import Application
import Domain
import Foundation
import Testing

private final class MemoryStore: PurchaseStore {
    var data = Ledger()
    func load() -> Ledger { data }
    func save(_ ledger: Ledger) throws { data = ledger }
}

private func makeGMTCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
}

private func gmtDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0) throws -> Date {
    let calendar = makeGMTCalendar()
    return try #require(calendar.date(from: DateComponents(
        year: year, month: month, day: day, hour: hour, minute: minute, second: second
    )))
}

@Test func chronologicalReplaySeparatesTransfersFromMarketGainsAndMatchesBalance() throws {
    let calendar = makeGMTCalendar()
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 1_000_000)
    let etf = Account(name: "VOO", kind: .investment, openingBalance: 100_000) // $1,000.00
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [bank, etf]))

    // Jan 10: Deposit $500.00 into ETF -> balanceBefore = $1,500.00
    let jan10 = try gmtDate(2026, 1, 10, 10)
    try session.savePurchase(Purchase(
        kind: .transfer, title: "Buy VOO", category: "Transfer",
        accountID: bank.id, destinationAccountID: etf.id, total: 50_000, date: jan10
    ))

    // Jan 31: Valuation $1,650.00 -> gain = +$150.00 (+10%)
    let jan31 = try gmtDate(2026, 1, 31, 23, 59, 59)
    let v1 = InvestmentValuation(accountID: etf.id, valueCents: 165_000, date: jan31, note: "Jan close", createdAt: jan31)
    try session.saveInvestmentValuation(v1)

    // Feb 15: Deposit $350.00 -> running = $2,000.00
    let feb15 = try gmtDate(2026, 2, 15, 9)
    try session.savePurchase(Purchase(
        kind: .transfer, title: "DCA Feb", category: "Transfer",
        accountID: bank.id, destinationAccountID: etf.id, total: 35_000, date: feb15
    ))

    // Feb 28: Valuation $1,900.00 -> gain = -$100.00 (-5%)
    let feb28 = try gmtDate(2026, 2, 28, 23, 59, 59)
    let v2 = InvestmentValuation(accountID: etf.id, valueCents: 190_000, date: feb28, note: "Feb dip", createdAt: feb28)
    try session.saveInvestmentValuation(v2)

    // Mar 05: Post-valuation transfer in $200.00 -> balance should be $2,100.00 with zero new gain
    let mar05 = try gmtDate(2026, 3, 5, 14)
    try session.savePurchase(Purchase(
        kind: .transfer, title: "DCA Mar", category: "Transfer",
        accountID: bank.id, destinationAccountID: etf.id, total: 20_000, date: mar05
    ))

    let resolved = session.ledger.resolvedInvestmentValuations(for: etf.id)
    #expect(resolved.count == 2)
    #expect(resolved[0].balanceBeforeCents == 150_000)
    #expect(resolved[0].gainCents == 15_000)
    #expect(abs((resolved[0].returnRate ?? 0) - 0.10) < 1e-9)

    #expect(resolved[1].balanceBeforeCents == 200_000)
    #expect(resolved[1].gainCents == -10_000)
    #expect(abs((resolved[1].returnRate ?? 0) - (-0.05)) < 1e-9)

    // Exact balance identity: opening(1000) + transfers(1050) + gains(50) == latest(1900) + postTransfer(200) == 2100
    #expect(session.ledger.balance(for: etf.id) == 210_000)
    #expect(session.ledger.balance(for: bank.id) == 895_000)

    let summary = session.ledger.investmentSummary(for: etf.id, asOf: mar05, calendar: calendar)
    #expect(summary.currentValueCents == 210_000)
    #expect(summary.totalGainCents == 5_000)
    // totalCapitalIn = 100_000 + 50_000 + 35_000 + 20_000 = 205_000
    #expect(summary.totalCapitalInCents == 205_000)
    #expect(abs((summary.totalReturnRate ?? 0) - (5_000.0 / 205_000.0)) < 1e-9)
    // Elapsed inclusive calendar months: Jan, Feb, Mar = 3 months -> 5_000 / 3 = 1_667 cents
    #expect(summary.averageMonthlyGainCents == 1_667)
}

@Test func backdatedTimestamp235959IncludesSameDayTransfersInBalanceBefore() throws {
    let calendar = makeGMTCalendar()
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 500_000)
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 100_000)
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [bank, fund]))

    let today = try gmtDate(2026, 3, 20, 15, 0, 0)
    let pickedBackdatedDay = try gmtDate(2026, 3, 15, 8, 0, 0)
    let resolvedTimestamp = InvestmentValuationTimestamp.resolve(
        pickedDay: pickedBackdatedDay,
        now: today,
        calendar: calendar
    )
    let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: resolvedTimestamp)
    #expect(comps.year == 2026)
    #expect(comps.month == 3)
    #expect(comps.day == 15)
    #expect(comps.hour == 23)
    #expect(comps.minute == 59)
    #expect(comps.second == 59)

    // Same-day resolution returns `now`
    let resolvedToday = InvestmentValuationTimestamp.resolve(pickedDay: today, now: today, calendar: calendar)
    #expect(resolvedToday == today)

    // Transfer logged late on Mar 15 at 23:59:00 counts toward balanceBefore for Mar 15 valuation at 23:59:59
    let lateTransfer = try gmtDate(2026, 3, 15, 23, 59, 0)
    try session.savePurchase(Purchase(
        kind: .transfer, title: "Late deposit", category: "Transfer",
        accountID: bank.id, destinationAccountID: fund.id, total: 50_000, date: lateTransfer
    ))

    #expect(session.ledger.investmentBalanceBefore(accountID: fund.id, on: resolvedTimestamp) == 150_000)

    let val = InvestmentValuation(accountID: fund.id, valueCents: 150_000, date: resolvedTimestamp, createdAt: today)
    try session.saveInvestmentValuation(val)
    let resolved = session.ledger.resolvedInvestmentValuations(for: fund.id)
    #expect(resolved.count == 1)
    #expect(resolved[0].balanceBeforeCents == 150_000)
    #expect(resolved[0].gainCents == 0)
}

@Test func partialWithdrawalUsesTotalCapitalInAndNeverExplodesReturnPercent() throws {
    let calendar = makeGMTCalendar()
    let bank = Account(name: "Bank", kind: .bank)
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 1_000_000) // $10,000
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [bank, fund]))

    let jan31 = try gmtDate(2026, 1, 31, 23, 59, 59)
    let feb10 = try gmtDate(2026, 2, 10, 12)
    let feb28 = try gmtDate(2026, 2, 28, 23, 59, 59)

    // Grow $10,000 -> $11,000 (+$1,000 gain)
    try session.saveInvestmentValuation(InvestmentValuation(
        accountID: fund.id, valueCents: 1_100_000, date: jan31, createdAt: jan31
    ))

    // Withdraw $9,500 back to bank -> balance drops to $1,500
    try session.savePurchase(Purchase(
        kind: .transfer, title: "Partial cashout", category: "Transfer",
        accountID: fund.id, destinationAccountID: bank.id, total: 950_000, date: feb10
    ))

    let summary = session.ledger.investmentSummary(for: fund.id, asOf: feb28, calendar: calendar)
    #expect(summary.currentValueCents == 150_000)
    #expect(summary.totalGainCents == 100_000)
    // totalCapitalIn stays $10,000 -> Total Return % is +10.00%, NOT +200%!
    #expect(summary.totalCapitalInCents == 1_000_000)
    #expect(abs((summary.totalReturnRate ?? 0) - 0.10) < 1e-9)
}

@Test func multipleValuationsSameMonthCalendarGroupingZeroValuationsAndZeroBalanceGuard() throws {
    let calendar = makeGMTCalendar()
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 0)
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [fund]))

    let mar20 = try gmtDate(2026, 3, 20, 12)

    // With 0 valuations: avg / month MUST be nil and totalReturnRate MUST be nil
    let empty = session.ledger.investmentSummary(for: fund.id, asOf: mar20, calendar: calendar)
    #expect(empty.averageMonthlyGainCents == nil)
    #expect(empty.totalReturnRate == nil)
    #expect(empty.latestValuation == nil)
    #expect(empty.monthlyPeriods.allSatisfy { !$0.hasUpdates && $0.gainCents == 0 })

    // Record first valuation from $0 balance -> balanceBefore == 0 -> returnRate == nil
    let mar05 = try gmtDate(2026, 3, 5, 23, 59, 59)
    let mar15 = try gmtDate(2026, 3, 15, 23, 59, 59)
    let mar15Second = InvestmentValuation(accountID: fund.id, valueCents: 90_000, date: mar15, note: "Intraday dip", createdAt: mar15.addingTimeInterval(30))
    let mar15First = InvestmentValuation(accountID: fund.id, valueCents: 120_000, date: mar15, note: "Mid-month", createdAt: mar15)

    try session.saveInvestmentValuation(InvestmentValuation(accountID: fund.id, valueCents: 100_000, date: mar05, createdAt: mar05))
    // Insert out of order to verify deterministic (date, createdAt, id) sorting
    try session.saveInvestmentValuation(mar15Second)
    try session.saveInvestmentValuation(mar15First)

    let summary = session.ledger.investmentSummary(for: fund.id, asOf: mar20, calendar: calendar)
    #expect(summary.valuations.count == 3)
    #expect(summary.valuations[0].returnRate == nil)
    #expect(summary.valuations[0].gainCents == 100_000)
    #expect(summary.valuations[1].id == mar15First.id)
    #expect(summary.valuations[1].gainCents == 20_000)
    #expect(summary.valuations[2].id == mar15Second.id)
    #expect(summary.valuations[2].gainCents == -30_000)

    // Total gain in Mar 2026 = +100_000 + 20_000 - 30_000 = +90_000 across 3 updates
    let marPeriod = try #require(summary.monthlyPeriods.first(where: { $0.id == "2026-03" }))
    #expect(marPeriod.gainCents == 90_000)
    #expect(marPeriod.updateCount == 3)
    #expect(marPeriod.hasUpdates == true)

    let febPeriod = try #require(summary.monthlyPeriods.first(where: { $0.id == "2026-02" }))
    #expect(febPeriod.gainCents == 0)
    #expect(febPeriod.updateCount == 0)
    #expect(febPeriod.hasUpdates == false)

    // totalCapitalIn is 0 so totalReturnRate stays nil (divide-by-zero guarded)
    #expect(summary.totalCapitalInCents == 0)
    #expect(summary.totalReturnRate == nil)
    #expect(summary.averageMonthlyGainCents == 90_000)

    // Excluding a valuation while editing preserves (date, createdAt, id) tie-breaking for balanceBefore
    #expect(session.ledger.investmentBalanceBefore(
        accountID: fund.id,
        on: mar15,
        excludingValuationID: mar15First.id
    ) == 100_000)
    #expect(session.ledger.investmentBalanceBefore(
        accountID: fund.id,
        on: mar15,
        excludingValuationID: mar15Second.id
    ) == 120_000)
}

@Test func int128ReplayHandlesNearLimitValuesWithoutOverflow() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 1_000_000_000_000)
    let fund = Account(name: "MegaFund", kind: .investment, openingBalance: 900_000_000_000)
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [bank, fund]))

    let jan = try gmtDate(2026, 1, 15, 12)
    let feb = try gmtDate(2026, 2, 15, 23, 59, 59)
    try session.savePurchase(Purchase(
        kind: .transfer, title: "Large deposit", category: "Transfer",
        accountID: bank.id, destinationAccountID: fund.id, total: 900_000_000_000, date: jan
    ))
    try session.saveInvestmentValuation(InvestmentValuation(
        accountID: fund.id, valueCents: 1_000_000_000_000, date: feb, createdAt: feb
    ))

    let resolved = session.ledger.resolvedInvestmentValuations(for: fund.id)
    #expect(resolved.count == 1)
    #expect(resolved[0].balanceBeforeCents == 1_800_000_000_000)
    #expect(resolved[0].gainCents == -800_000_000_000)
    #expect(session.ledger.balance(for: fund.id) == 1_000_000_000_000)
}

@Test func editAndDeleteValuationRecalculateSubsequentGainsAndRejectStaleEdits() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 100_000)
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [bank, fund]))

    let jan = try gmtDate(2026, 1, 31, 23, 59, 59)
    let feb = try gmtDate(2026, 2, 28, 23, 59, 59)

    let v1 = InvestmentValuation(accountID: fund.id, valueCents: 110_000, date: jan, createdAt: jan)
    let v2 = InvestmentValuation(accountID: fund.id, valueCents: 125_000, date: feb, createdAt: feb)
    try session.saveInvestmentValuation(v1)
    try session.saveInvestmentValuation(v2)

    #expect(session.ledger.resolvedInvestmentValuations(for: fund.id).map(\.gainCents) == [10_000, 15_000])
    #expect(session.ledger.balance(for: fund.id) == 125_000)

    // Edit v1 from $1,100 -> $1,200; v2's gain should automatically shrink from +$150 to +$50
    var editedV1 = session.ledger.investmentValuations[0]
    editedV1.valueCents = 120_000
    try session.saveInvestmentValuation(editedV1)
    #expect(session.ledger.resolvedInvestmentValuations(for: fund.id).map(\.gainCents) == [20_000, 5_000])
    #expect(session.ledger.balance(for: fund.id) == 125_000)

    // Stale edit using old revision fails
    #expect(throws: LedgerError.staleEdit) {
        try session.saveInvestmentValuation(v1)
    }

    // Delete v1; v2 now computes gain directly from openingBalance ($1,000 -> $1,250 = +$250)
    try session.deleteInvestmentValuation(id: v1.id)
    let remaining = session.ledger.resolvedInvestmentValuations(for: fund.id)
    #expect(remaining.count == 1)
    #expect(remaining[0].balanceBeforeCents == 100_000)
    #expect(remaining[0].gainCents == 25_000)
    #expect(session.ledger.balance(for: fund.id) == 125_000)

    // Edit v2 to $0.00 (total wipeout)
    var zeroed = session.ledger.investmentValuations[0]
    zeroed.valueCents = 0
    try session.saveInvestmentValuation(zeroed)
    #expect(session.ledger.balance(for: fund.id) == 0)
    #expect(session.ledger.resolvedInvestmentValuations(for: fund.id)[0].gainCents == -100_000)
}

@Test func valuationsAreStrictlyExcludedFromIncomeSpendingBudgetsAndCashFlow() throws {
    let calendar = makeGMTCalendar()
    let jan15 = try gmtDate(2026, 1, 15, 12)
    let jan31 = try gmtDate(2026, 1, 31, 23, 59, 59)

    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let fund = Account(name: "ETF", kind: .investment, openingBalance: 200_000)
    let overallBudget = Budget(category: nil, limit: 50_000)
    let foodBudget = Budget(category: "Food", limit: 20_000)
    let session = try LedgerSession(
        store: MemoryStore(),
        initial: Ledger(accounts: [bank, fund], budgets: [overallBudget, foodBudget])
    )

    try session.savePurchase(Purchase(kind: .income, title: "Paycheck", category: "Salary", accountID: bank.id, total: 300_000, date: jan15))
    try session.savePurchase(Purchase(kind: .expense, title: "Groceries", category: "Food", accountID: bank.id, total: 10_000, date: jan15))

    let summaryBefore = session.ledger.summary(in: jan15, calendar: calendar)
    let budgetsBefore = session.ledger.budgetProgress(in: jan15, calendar: calendar)
    let breakdownBefore = session.ledger.categoryBreakdown(in: jan15, calendar: calendar)
    let trendBefore = session.ledger.cashFlowTrend(endingIn: jan15, months: 6, calendar: calendar)

    // Add large positive and negative investment valuations
    try session.saveInvestmentValuation(InvestmentValuation(accountID: fund.id, valueCents: 350_000, date: jan15, createdAt: jan15))
    try session.saveInvestmentValuation(InvestmentValuation(accountID: fund.id, valueCents: 180_000, date: jan31, createdAt: jan31))

    #expect(session.ledger.summary(in: jan15, calendar: calendar).paid == summaryBefore.paid)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).spent == summaryBefore.spent)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).income == summaryBefore.income)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).balance == summaryBefore.balance)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).purchases == summaryBefore.purchases)
    #expect(session.ledger.budgetProgress(in: jan15, calendar: calendar) == budgetsBefore)
    #expect(session.ledger.categoryBreakdown(in: jan15, calendar: calendar) == breakdownBefore)
    #expect(session.ledger.cashFlowTrend(endingIn: jan15, months: 6, calendar: calendar) == trendBefore)
}

@Test func valuationValidationBoundsHistoricalAccountsKindLockAndClearTransactions() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000)
    let fund = Account(name: "ETF", kind: .investment, openingBalance: 100_000, currencyCode: "USD")
    let archivedETF = Account(name: "Old ETF", kind: .investment, openingBalance: 10_000, isArchived: true)
    let deletedETF = Account(name: "Closed ETF", kind: .investment, openingBalance: 20_000, isDeleted: true)
    let now = try gmtDate(2026, 3, 15, 23, 59, 59)

    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [bank, fund]))

    // Zero and max values validate cleanly
    let zeroVal = InvestmentValuation(accountID: fund.id, valueCents: 0, date: now, note: "Zero", createdAt: now)
    let maxVal = InvestmentValuation(
        accountID: fund.id,
        valueCents: InvestmentValuation.allowedValues.upperBound,
        date: now.addingTimeInterval(60),
        createdAt: now.addingTimeInterval(60)
    )
    try session.saveInvestmentValuation(zeroVal)
    try session.saveInvestmentValuation(maxVal)

    // Negative, over-limit, non-investment, unknown, and non-finite dates are rejected
    let invalidCases: [InvestmentValuation] = [
        InvestmentValuation(accountID: fund.id, valueCents: -1, date: now, createdAt: now),
        InvestmentValuation(accountID: fund.id, valueCents: InvestmentValuation.allowedValues.upperBound + 1, date: now, createdAt: now),
        InvestmentValuation(accountID: bank.id, valueCents: 10_000, date: now, createdAt: now),
        InvestmentValuation(accountID: UUID(), valueCents: 10_000, date: now, createdAt: now),
        InvestmentValuation(accountID: fund.id, valueCents: 10_000, date: Date(timeIntervalSinceReferenceDate: .nan), createdAt: now),
        InvestmentValuation(accountID: fund.id, valueCents: 10_000, date: now, createdAt: Date(timeIntervalSinceReferenceDate: .infinity))
    ]
    for bad in invalidCases {
        #expect(throws: LedgerError.self) {
            try session.saveInvestmentValuation(bad)
        }
    }

    // Duplicate IDs rejected on replaceLedger / validate
    #expect(throws: LedgerError.staleEdit) {
        try session.replaceLedger(Ledger(accounts: [bank, fund], investmentValuations: [zeroVal, zeroVal]))
    }

    // Account kind and currency are locked while valuations exist
    var changeKind = session.ledger.accounts[1]
    changeKind.kind = .bank
    #expect(throws: LedgerError.self) {
        try session.saveAccount(changeKind)
    }

    var changeCurrency = session.ledger.accounts[1]
    changeCurrency.currencyCode = "SGD"
    #expect(throws: LedgerError.self) {
        try session.saveAccount(changeCurrency)
    }

    // clearTransactions clears valuations, retires their IDs, and unlocks kind & currency
    try session.clearTransactions()
    #expect(session.ledger.investmentValuations.isEmpty)
    #expect(session.ledger.hasActivity(for: fund.id) == false)
    #expect(throws: LedgerError.staleEdit) {
        try session.saveInvestmentValuation(zeroVal)
    }

    var unlocked = session.ledger.accounts[1]
    unlocked.kind = .savings
    unlocked.currencyCode = "SGD"
    try session.saveAccount(unlocked)
    #expect(session.ledger.accounts[1].kind == .savings)
    #expect(session.ledger.accounts[1].currencyCode == "SGD")

    // Historical valuations on archived and soft-deleted investment accounts remain valid
    let archivedVal = InvestmentValuation(accountID: archivedETF.id, valueCents: 12_000, date: now, createdAt: now)
    let deletedVal = InvestmentValuation(accountID: deletedETF.id, valueCents: 25_000, date: now, createdAt: now)
    try session.replaceLedger(Ledger(
        accounts: [bank, archivedETF, deletedETF],
        investmentValuations: [archivedVal, deletedVal]
    ))
    #expect(session.ledger.investmentValuations.count == 2)
}

@Test func multiCurrencyPortfolioSummaryConvertsToBaseAndExcludesArchivedAndDeleted() throws {
    let calendar = makeGMTCalendar()
    let jan31 = try gmtDate(2026, 1, 31, 23, 59, 59)
    let feb28 = try gmtDate(2026, 2, 28, 23, 59, 59)

    let myrFund = Account(name: "MYR Fund", kind: .investment, openingBalance: 100_000, currencyCode: "MYR")
    let usdFund = Account(name: "USD ETF", kind: .investment, openingBalance: 100_000, currencyCode: "USD")
    let archivedFund = Account(name: "Archived ETF", kind: .investment, openingBalance: 50_000, currencyCode: "USD", isArchived: true)
    let deletedFund = Account(name: "Deleted ETF", kind: .investment, openingBalance: 50_000, currencyCode: "USD", isDeleted: true)
    let bank = Account(name: "Bank", kind: .bank, currencyCode: "MYR")

    let session = try LedgerSession(
        store: MemoryStore(),
        initial: Ledger(
            accounts: [bank, myrFund, usdFund, archivedFund, deletedFund],
            currencyCode: "MYR",
            exchangeRates: ["USD": 4.50]
        )
    )

    // MYR Fund: 100_000 -> 110_000 (gain +10_000 MYR)
    try session.saveInvestmentValuation(InvestmentValuation(accountID: myrFund.id, valueCents: 110_000, date: jan31, createdAt: jan31))
    // USD ETF: 100_000 -> 120_000 (gain +20_000 USD = +90_000 MYR, value = 540_000 MYR)
    try session.saveInvestmentValuation(InvestmentValuation(accountID: usdFund.id, valueCents: 120_000, date: feb28, createdAt: feb28))
    // Archived ETF valuation should NOT enter active portfolio summary
    try session.saveInvestmentValuation(InvestmentValuation(accountID: archivedFund.id, valueCents: 999_000, date: feb28, createdAt: feb28))

    let portfolio = session.ledger.investmentsPortfolioSummary(asOf: feb28, calendar: calendar)
    #expect(portfolio.baseCurrencyCode == "MYR")
    #expect(portfolio.accountCount == 2)
    // Total Value = 110_000 MYR + (120_000 * 4.50 = 540_000 MYR) = 650_000 MYR
    #expect(portfolio.totalValueBaseCents == 650_000)
    // Total Gain = 10_000 MYR + (20_000 * 4.50 = 90_000 MYR) = 100_000 MYR
    #expect(portfolio.totalGainBaseCents == 100_000)
    // Total Capital In = 100_000 MYR + (100_000 * 4.50 = 450_000 MYR) = 550_000 MYR
    #expect(portfolio.totalCapitalInBaseCents == 550_000)
    #expect(abs((portfolio.totalReturnRate ?? 0) - (100_000.0 / 550_000.0)) < 1e-9)
    #expect(portfolio.lastUpdated == feb28)
}
