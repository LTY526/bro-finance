import Application
import Domain
import Foundation
import Testing

private func utcCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    cal.locale = Locale(identifier: "en_US")
    return cal
}

private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    utcCalendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@Test func multiYearWeeklyMonthlyYearlyGenerationAndYearMarkers() {
    let cal = utcCalendar()
    let bank = Account(
        name: "Bank",
        kind: .bank,
        openingBalance: 100_000,
        openedAt: utcDate(2025, 1, 15)
    )
    let salary = Purchase(
        kind: .income,
        title: "Salary",
        category: "Salary",
        accountID: bank.id,
        total: 50_000,
        date: utcDate(2026, 2, 10)
    )
    let ledger = Ledger(accounts: [bank], purchases: [salary])
    let asOf = utcDate(2026, 12, 15)

    // Monthly spans Jan 2025 through Dec 2026 (24 months) with Dec '25 / Jan '26 year markers.
    let monthly = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)
    #expect(monthly.granularity.windowSize == 12)
    #expect(monthly.points.count == 24)
    #expect(monthly.points.first?.label == "Jan '25")
    #expect(monthly.points[11].label == "Dec '25")
    #expect(monthly.points[12].label == "Jan '26")
    #expect(monthly.points.last?.label == "Dec")
    #expect(monthly.points.last?.primaryValue == 150_000)

    // Weekly spans multi-year weeks and has 12-week window size.
    let weekly = ledger.balanceHistory(accountID: nil, granularity: .week, asOf: asOf, calendar: cal)
    #expect(weekly.granularity.windowSize == 12)
    #expect(weekly.points.count >= 100)
    #expect(weekly.points.last?.primaryValue == 150_000)

    // Yearly spans at least 5 years (2022...2026) and preserves openedAt boundary.
    let yearly = ledger.balanceHistory(accountID: nil, granularity: .year, asOf: asOf, calendar: cal)
    #expect(yearly.granularity.windowSize == 5)
    #expect(yearly.points.map(\.label) == ["2022", "2023", "2024", "2025", "2026"])
    #expect(yearly.points[2].primaryValue == 0)       // 2024: before openedAt
    #expect(yearly.points[3].primaryValue == 100_000) // 2025: opened
    #expect(yearly.points[4].primaryValue == 150_000) // 2026: opened + salary
}

@Test func openedAtEffectiveStartAnchoringAndNoFakeDipOnBackdatedTransactions() {
    let cal = utcCalendar()
    let asOf = utcDate(2026, 12, 15)

    // Case 1: Default openedAt == nil keeps openingBalance across all generated periods.
    let defaultBank = Account(name: "Default", kind: .bank, openingBalance: 25_000)
    #expect(defaultBank.openedAt == nil)
    let defaultSeries = Ledger(accounts: [defaultBank]).balanceHistory(
        accountID: defaultBank.id,
        granularity: .month,
        asOf: asOf,
        calendar: cal
    )
    #expect(defaultSeries.points.count == 12)
    #expect(defaultSeries.points.allSatisfy { $0.primaryValue == 25_000 })

    // Case 2: Explicit openedAt in June 2026 excludes openingBalance from Jan-May 2026.
    let midYearBank = Account(
        name: "MidYear",
        kind: .bank,
        openingBalance: 40_000,
        openedAt: utcDate(2026, 6, 1)
    )
    let midYearSeries = Ledger(accounts: [midYearBank]).balanceHistory(
        accountID: midYearBank.id,
        granularity: .month,
        asOf: asOf,
        calendar: cal
    )
    #expect(midYearSeries.points[0].primaryValue == 0)      // Jan 2026
    #expect(midYearSeries.points[4].primaryValue == 0)      // May 2026
    #expect(midYearSeries.points[5].primaryValue == 40_000) // Jun 2026
    #expect(midYearSeries.points[11].primaryValue == 40_000)

    // Case 3: Backdated expense in April 2026 before openedAt (June 2026) pulls effectiveStart
    // to April so openingBalance enters before the expense (no fake negative dip!).
    let backdatedExpense = Purchase(
        kind: .expense,
        title: "Early charge",
        category: "Food",
        accountID: midYearBank.id,
        total: 5_000,
        date: utcDate(2026, 4, 10)
    )
    let backdatedLedger = Ledger(accounts: [midYearBank], purchases: [backdatedExpense])
    let backdatedSeries = backdatedLedger.balanceHistory(
        accountID: midYearBank.id,
        granularity: .month,
        asOf: asOf,
        calendar: cal
    )
    #expect(backdatedSeries.points[2].primaryValue == 0)      // Mar 2026: before effectiveStart
    #expect(backdatedSeries.points[3].primaryValue == 35_000) // Apr 2026: 40_000 - 5_000 (not -5_000!)
    #expect(backdatedSeries.points[5].primaryValue == 35_000) // Jun 2026: no double count
    #expect(backdatedSeries.points.last?.primaryValue == backdatedLedger.balance(for: midYearBank.id))
}

@Test func combinedHistoryScopesToVisibleAccountsIncludingArchivedAndExcludingSoftDeleted() {
    let cal = utcCalendar()
    let asOf = utcDate(2026, 12, 15)

    let active = Account(name: "Bank", kind: .bank, openingBalance: 10_000)
    let archived = Account(name: "Archived Savings", kind: .savings, openingBalance: 5_000, isArchived: true)
    let deleted = Account(name: "Deleted Cash", kind: .cash, openingBalance: 99_000, isDeleted: true)
    let card = Account(name: "Card", kind: .creditCard, openingBalance: -2_000)

    let ledger = Ledger(accounts: [active, archived, deleted, card])
    let series = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)
    let last = series.points.last

    #expect(last?.primaryValue == 13_000)   // 10_000 + 5_000 - 2_000 (excludes 99_000 deleted)
    #expect(last?.availableValue == 15_000) // liquid visible: 10_000 + 5_000
    #expect(last?.secondaryValue == 2_000)  // debt: 2_000
}

@Test func monthStartDayFinancialMonthsAreHonored() {
    let cal = utcCalendar()
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 10_000)
    let nov24 = Purchase(kind: .expense, title: "Before cycle", category: "Food", accountID: bank.id, total: 1_000, date: utcDate(2026, 11, 24))
    let nov25 = Purchase(kind: .expense, title: "Start of new cycle", category: "Food", accountID: bank.id, total: 2_500, date: utcDate(2026, 11, 25))
    let ledger = Ledger(accounts: [bank], purchases: [nov24, nov25], monthStartDay: 25)

    let asOf = utcDate(2026, 12, 15) // Inside cycle 25 Nov – 24 Dec 2026
    let series = ledger.balanceHistory(accountID: bank.id, granularity: .month, asOf: asOf, calendar: cal)

    let currentCycle = series.points[series.currentPeriodIndex]
    let priorCycle = series.points[series.currentPeriodIndex - 1]

    #expect(priorCycle.outflows == 1_000)
    #expect(priorCycle.primaryValue == 9_000)
    #expect(currentCycle.outflows == 2_500)
    #expect(currentCycle.primaryValue == 6_500)
    #expect(currentCycle.fullLabel == ledger.monthLabel(containing: asOf, calendar: cal))
}

@Test func futureDatedTransactionsPreserveAsOfAndFinalPresentDayParity() {
    let cal = utcCalendar()
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000)
    let decExpense = Purchase(kind: .expense, title: "Rent", category: "Home", accountID: bank.id, total: 10_000, date: utcDate(2026, 12, 5))
    let futureIncome = Purchase(kind: .income, title: "Bonus", category: "Salary", accountID: bank.id, total: 20_000, date: utcDate(2027, 2, 1))
    let ledger = Ledger(accounts: [bank], purchases: [decExpense, futureIncome])

    let asOf = utcDate(2026, 12, 15)
    let series = ledger.balanceHistory(accountID: bank.id, granularity: .month, asOf: asOf, calendar: cal)

    // Intervals extend through Feb 2027 (max(asOf, latestActivity)).
    let asOfPoint = series.points[series.currentPeriodIndex]
    let finalPoint = series.points.last!

    #expect(asOfPoint.primaryValue == 40_000)
    #expect(asOfPoint.primaryValue == ledger.balance(for: bank.id, asOf: asOf))
    #expect(finalPoint.primaryValue == 60_000)
    #expect(finalPoint.primaryValue == ledger.balance(for: bank.id))
    #expect(series.currentPeriodIndex == series.points.count - 3) // Dec 2026, Jan 2027, Feb 2027
}

private final class HistoryMemoryStore: PurchaseStore {
    var data = Ledger()
    func load() -> Ledger { data }
    func save(_ ledger: Ledger) throws { data = ledger }
}

@Test func closedGoalsPreserveHistoricalReservedAndAvailableBalances() throws {
    let cal = utcCalendar()
    let bankA = Account(name: "Bank A", kind: .bank, openingBalance: 100_000)
    let bankB = Account(name: "Bank B", kind: .savings, openingBalance: 50_000)
    let goal1 = SavingsGoal(name: "Trip", targetCents: 40_000)
    let goal2 = SavingsGoal(name: "Laptop", targetCents: 30_000)
    let session = try LedgerSession(store: HistoryMemoryStore(), initial: Ledger(accounts: [bankA, bankB], savingsGoals: [goal1, goal2]))

    // Jan: Top up Trip from Bank A ($300) and Laptop from Bank B ($200).
    try session.topUpSavingsGoal(goalID: goal1.id, accountID: bankA.id, amount: 30_000, date: utcDate(2026, 1, 10))
    try session.topUpSavingsGoal(goalID: goal2.id, accountID: bankB.id, amount: 20_000, date: utcDate(2026, 1, 15))
    // Feb: Withdraw $50 from Trip on Bank A -> Bank A reserved = $250.
    try session.withdrawFromSavingsGoal(goalID: goal1.id, accountID: bankA.id, amount: 5_000, date: utcDate(2026, 2, 12))
    // Mar: Close Trip to respective accounts (releases $250 on Bank A, no transfers).
    try session.closeSavingsGoalToRespectiveAccounts(id: goal1.id, status: .cancelled, date: utcDate(2026, 3, 20))
    // Apr: Close Laptop consolidating to Bank A (releases $200 on Bank B and creates $200 transfer Bank B -> Bank A).
    try session.closeSavingsGoalToSingleAccount(id: goal2.id, destinationAccountID: bankA.id, status: .cancelled, date: utcDate(2026, 4, 15))

    let ledger = session.ledger

    let asOf = utcDate(2026, 6, 15)
    let bankASeries = ledger.balanceHistory(accountID: bankA.id, granularity: .month, asOf: asOf, calendar: cal)
    let combined = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)

    func point(in series: BalanceHistorySeries, year: Int, month: Int) -> HistoryPeriodPoint {
        let target = utcDate(year, month, 1, hour: 0)
        return series.points.first { $0.interval.start == target }!
    }

    // Bank A: Jan reserved 30_000, Feb reserved 25_000, Mar reserved 0, Apr balance 120_000 & reserved 0.
    #expect(point(in: bankASeries, year: 2026, month: 1).secondaryValue == 30_000)
    #expect(point(in: bankASeries, year: 2026, month: 1).availableValue == 70_000)
    #expect(point(in: bankASeries, year: 2026, month: 2).secondaryValue == 25_000)
    #expect(point(in: bankASeries, year: 2026, month: 2).availableValue == 75_000)
    #expect(point(in: bankASeries, year: 2026, month: 3).secondaryValue == 0)
    #expect(point(in: bankASeries, year: 2026, month: 3).availableValue == 100_000)
    #expect(point(in: bankASeries, year: 2026, month: 4).primaryValue == 120_000)
    #expect(point(in: bankASeries, year: 2026, month: 4).secondaryValue == 0)
    #expect(bankASeries.points.last?.primaryValue == ledger.balance(for: bankA.id))
    #expect(bankASeries.points.last?.secondaryValue == ledger.reservedAmount(for: bankA.id))
    #expect(bankASeries.points.last?.availableValue == ledger.availableBalance(for: bankA.id))

    // Combined: Net worth stays 150_000 every month; Available reflects exact historical reserves!
    #expect(point(in: combined, year: 2026, month: 1).primaryValue == 150_000)
    #expect(point(in: combined, year: 2026, month: 1).availableValue == 100_000) // 150k - 30k - 20k
    #expect(point(in: combined, year: 2026, month: 2).availableValue == 105_000) // 150k - 25k - 20k
    #expect(point(in: combined, year: 2026, month: 3).availableValue == 130_000) // 150k - 20k
    #expect(point(in: combined, year: 2026, month: 4).availableValue == 150_000) // all released
}

@Test func investmentValuationGainsEnterChronologicallyWithoutRetroactiveShift() {
    let cal = utcCalendar()
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000)
    let voo = Account(name: "VOO", kind: .investment, openingBalance: 100_000)
    let deposit = Purchase(
        kind: .transfer,
        title: "Buy VOO",
        category: "Transfer",
        accountID: bank.id,
        destinationAccountID: voo.id,
        total: 20_000,
        date: utcDate(2026, 2, 10)
    )
    let valMar = InvestmentValuation(accountID: voo.id, valueCents: 135_000, date: utcDate(2026, 3, 25), createdAt: utcDate(2026, 3, 25))
    let valMay = InvestmentValuation(accountID: voo.id, valueCents: 130_000, date: utcDate(2026, 5, 20), createdAt: utcDate(2026, 5, 20))

    let ledger = Ledger(accounts: [bank, voo], purchases: [deposit], investmentValuations: [valMar, valMay])
    let asOf = utcDate(2026, 6, 15)

    let vooSeries = ledger.balanceHistory(accountID: voo.id, granularity: .month, asOf: asOf, calendar: cal)
    let netWorthSeries = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)

    func point(in series: BalanceHistorySeries, month: Int) -> HistoryPeriodPoint {
        series.points.first { $0.interval.start == utcDate(2026, month, 1, hour: 0) }!
    }

    // VOO: Jan 100k, Feb 120k (transfer in), Mar 135k (+15k gain), Apr 135k, May 130k (-5k loss).
    #expect(point(in: vooSeries, month: 1).primaryValue == 100_000)
    #expect(point(in: vooSeries, month: 2).primaryValue == 120_000)
    #expect(point(in: vooSeries, month: 3).primaryValue == 135_000)
    #expect(point(in: vooSeries, month: 4).primaryValue == 135_000)
    #expect(point(in: vooSeries, month: 5).primaryValue == 130_000)
    #expect(vooSeries.points.last?.primaryValue == ledger.balance(for: voo.id))

    // Combined Net Worth: Jan 150k, Feb 150k (internal transfer neutral), Mar 165k, May 160k.
    #expect(point(in: netWorthSeries, month: 1).primaryValue == 150_000)
    #expect(point(in: netWorthSeries, month: 2).primaryValue == 150_000)
    #expect(point(in: netWorthSeries, month: 3).primaryValue == 165_000)
    #expect(point(in: netWorthSeries, month: 5).primaryValue == 160_000)
    #expect(point(in: netWorthSeries, month: 5).availableValue == 30_000) // Bank only (investment not liquid)
}

@Test func inflowsOutflowsAndDecoupledGrossCategoryBreakdowns() {
    let cal = utcCalendar()
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let wallet = Account(name: "Wallet", kind: .wallet, openingBalance: 10_000)
    let dec = utcDate(2026, 12, 10)

    // Split dinner: $100 gross paid from Bank, friend owes $50 and repays $50 into Wallet.
    let friend = Share(name: "Alex", amount: 5_000)
    let repayment = Repayment(shareID: friend.id, accountID: wallet.id, amount: 5_000, date: utcDate(2026, 12, 12))
    let dinner = Purchase(
        kind: .expense,
        title: "Dinner",
        category: "Food/Dinner",
        accountID: bank.id,
        total: 10_000,
        date: dec,
        shares: [friend],
        repayments: [repayment]
    )
    let bus = Purchase(kind: .expense, title: "Bus", category: "Transportation/Bus", accountID: wallet.id, total: 2_500, date: dec)
    let salary = Purchase(kind: .income, title: "Payroll", category: "Salary", accountID: bank.id, total: 40_000, date: dec)
    let bonus = Purchase(kind: .income, title: "Dividend", category: "Investment", accountID: bank.id, total: 10_000, date: dec)
    let transfer = Purchase(
        kind: .transfer,
        title: "Top up wallet",
        category: "Transfer",
        accountID: bank.id,
        destinationAccountID: wallet.id,
        total: 8_000,
        date: dec
    )

    let ledger = Ledger(accounts: [bank, wallet], purchases: [dinner, bus, salary, bonus, transfer])
    let asOf = utcDate(2026, 12, 15)

    // 1. Single account (Bank): Inflows = 40k + 10k = 50k; Outflows = 10k dinner + 8k transfer = 18k.
    let bankSeries = ledger.balanceHistory(accountID: bank.id, granularity: .month, asOf: asOf, calendar: cal)
    let bankDec = bankSeries.points.last!
    #expect(bankDec.inflows == 50_000)
    #expect(bankDec.outflows == 18_000)
    #expect(bankDec.cashFlow == 32_000)

    // 2. Single account (Wallet): Inflows = 5k repayment + 8k transfer in = 13k; Outflows = 2.5k bus.
    let walletSeries = ledger.balanceHistory(accountID: wallet.id, granularity: .month, asOf: asOf, calendar: cal)
    let walletDec = walletSeries.points.last!
    #expect(walletDec.inflows == 13_000)
    #expect(walletDec.outflows == 2_500)
    #expect(walletDec.cashFlow == 10_500)

    // 3. Combined: Internal transfer nets to 0!
    // Inflows = 40k + 10k income + 5k repayment = 55k; Outflows = 10k + 2.5k = 12.5k.
    let combined = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)
    let combinedDec = combined.points.last!
    #expect(combinedDec.inflows == 55_000)
    #expect(combinedDec.outflows == 12_500)
    #expect(combinedDec.cashFlow == 42_500)

    // 4. Category breakdowns use GROSS purchase.total (decoupled from Insights netCost!).
    let insightsBreakdown = ledger.categoryBreakdown(in: asOf, calendar: cal)
    let insightsFood = insightsBreakdown.first { $0.parent == "Food" }
    #expect(insightsFood?.spent == 5_000) // Insights uses netCost ($50)

    let historyFood = combinedDec.expenseCategories.first { $0.parent == "Food" }
    let historyTransport = combinedDec.expenseCategories.first { $0.parent == "Transportation" }
    #expect(historyFood?.amount == 10_000) // Balance History uses gross total ($100)
    #expect(historyTransport?.amount == 2_500)
    #expect(abs((historyFood?.shareOfTotal ?? 0) - 0.8) < 0.0001)      // 10_000 / 12_500 = 80%
    #expect(abs((historyTransport?.shareOfTotal ?? 0) - 0.2) < 0.0001) // 2_500 / 12_500 = 20%

    // 5. Income categories compute shares across income categories.
    #expect(combinedDec.incomeCategories.map(\.parent) == ["Salary", "Investment"])
    #expect(combinedDec.incomeCategories[0].amount == 40_000)
    #expect(abs(combinedDec.incomeCategories[0].shareOfTotal - 0.8) < 0.0001)
    #expect(combinedDec.incomeCategories[1].amount == 10_000)
    #expect(abs(combinedDec.incomeCategories[1].shareOfTotal - 0.2) < 0.0001)
}

@Test func multiCurrencyCombinedHistoryFlagAndConversion() {
    let cal = utcCalendar()
    let asOf = utcDate(2026, 12, 15)

    let myrBank = Account(name: "MYR Bank", kind: .bank, openingBalance: 100_000, currencyCode: "MYR")
    let sgdWallet = Account(name: "SGD Wallet", kind: .wallet, openingBalance: 10_000, currencyCode: "SGD")
    let expenseSGD = Purchase(kind: .expense, title: "Coffee", category: "Food", accountID: sgdWallet.id, total: 1_000, date: utcDate(2026, 12, 10))

    let multiLedger = Ledger(
        accounts: [myrBank, sgdWallet],
        purchases: [expenseSGD],
        currencyCode: "MYR",
        exchangeRates: ["SGD": 3.5]
    )
    let multiSeries = multiLedger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)
    #expect(multiSeries.isMultiCurrencyCombined == true)
    #expect(multiSeries.currencyCode == "MYR")
    // MYR 100_000 + (SGD 9_000 * 3.5 = 31_500) = 131_500
    #expect(multiSeries.points.last?.primaryValue == 131_500)
    #expect(multiSeries.points.last?.outflows == 3_500)
    #expect(multiSeries.points.last?.expenseCategories.first?.amount == 3_500)

    // Single-account history for foreign account uses native currency and sets isMultiCurrencyCombined = false.
    let sgdSeries = multiLedger.balanceHistory(accountID: sgdWallet.id, granularity: .month, asOf: asOf, calendar: cal)
    #expect(sgdSeries.isMultiCurrencyCombined == false)
    #expect(sgdSeries.currencyCode == "SGD")
    #expect(sgdSeries.points.last?.primaryValue == 9_000)

    // Single-currency combined ledger matching base currency sets isMultiCurrencyCombined = false.
    let singleLedger = Ledger(accounts: [myrBank], currencyCode: "MYR")
    let singleCombined = singleLedger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)
    #expect(singleCombined.isMultiCurrencyCombined == false)

    // Combined ledger whose only visible account is foreign still converts at current FX rates.
    let foreignOnlyLedger = Ledger(
        accounts: [sgdWallet],
        purchases: [expenseSGD],
        currencyCode: "MYR",
        exchangeRates: ["SGD": 3.5]
    )
    let foreignCombined = foreignOnlyLedger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)
    #expect(foreignCombined.isMultiCurrencyCombined == true)
    #expect(foreignCombined.currencyCode == "MYR")
    #expect(foreignCombined.points.last?.primaryValue == 31_500)
}

@Test func balanceHistoryGroupsUncategorizedPurchasesCleanlyInFlowsAndCategoryBreakdown() {
    let cal = utcCalendar()
    let asOf = utcDate(2026, 12, 15)
    let bank = Account(
        name: "Bank",
        kind: .bank,
        openingBalance: 100_000,
        currencyCode: "USD",
        displayAtShortcut: true,
        openedAt: utcDate(2026, 10, 1)
    )
    let quickExpense = Purchase(
        kind: .expense,
        title: "Shortcut coffee",
        category: Purchase.uncategorizedCategory,
        accountID: bank.id,
        total: 2_500,
        date: utcDate(2026, 12, 10)
    )
    let foodExpense = Purchase(
        kind: .expense,
        title: "Lunch",
        category: "Food/Lunch",
        accountID: bank.id,
        total: 7_500,
        date: utcDate(2026, 12, 11)
    )
    let quickIncome = Purchase(
        kind: .income,
        title: "Refund",
        category: "uncategorized",
        accountID: bank.id,
        total: 4_000,
        date: utcDate(2026, 12, 12)
    )

    let ledger = Ledger(
        accounts: [bank],
        purchases: [quickExpense, foodExpense, quickIncome],
        currencyCode: "USD",
        defaultShortcutAccountID: bank.id
    )
    let series = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: cal)
    let dec = series.points.last!

    #expect(dec.outflows == 10_000)
    #expect(dec.inflows == 4_000)
    #expect(dec.cashFlow == -6_000)
    #expect(dec.primaryValue == 94_000)
    #expect(dec.expenseCategories.count == 2)
    #expect(dec.expenseCategories[0].parent == "Food")
    #expect(abs(dec.expenseCategories[0].shareOfTotal - 0.75) < 0.0001)
    #expect(dec.expenseCategories[1].parent == Purchase.uncategorizedCategory)
    #expect(dec.expenseCategories[1].amount == 2_500)
    #expect(abs(dec.expenseCategories[1].shareOfTotal - 0.25) < 0.0001)
    #expect(dec.expenseCategories[1].purchases.map(\.id) == [quickExpense.id])

    #expect(dec.incomeCategories.count == 1)
    #expect(dec.incomeCategories[0].parent == Purchase.uncategorizedCategory)
    #expect(dec.incomeCategories[0].amount == 4_000)
    #expect(abs(dec.incomeCategories[0].shareOfTotal - 1.0) < 0.0001)
}
