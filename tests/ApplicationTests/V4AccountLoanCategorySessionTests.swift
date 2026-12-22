import Application
import Domain
import Foundation
import Testing

private final class V4MemoryStore: PurchaseStore {
    var ledger: Ledger
    init(_ ledger: Ledger = Ledger()) { self.ledger = ledger }
    func load() throws -> Ledger { ledger }
    func save(_ ledger: Ledger) throws { self.ledger = ledger }
}

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    let calendar = utcCalendar()
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@Suite("v4 Application — Sessions, Insights, Balance History & Category Workflows")
struct V4AccountLoanCategorySessionTests {
    @Test("Reducing balance loan session lifecycle: PMT, same-day rate tie-break, promotion from simple/nil & balance sync")
    func reducingBalanceLoanSessionLifecycle() throws {
        let calendar = utcCalendar()
        let day1 = utcDate(2026, 3, 1, hour: 9)
        let loan = Account(
            name: "Home Mortgage",
            kind: .loan,
            openingBalance: -10_000_000, // RM 100,000.00
            currencyCode: "MYR",
            loanConfig: LoanConfig(
                interestMethod: .reducingBalance,
                originalPrincipal: 10_000_000,
                tenureMonths: 360,
                annualInterestRate: 4.20,
                paidInstallments: 0
            )
        )
        let simpleLoan = Account(
            name: "Simple Loan",
            kind: .loan,
            openingBalance: -500_000,
            currencyCode: "MYR",
            loanConfig: LoanConfig(interestMethod: .simple)
        )
        let unconfiguredLoan = Account(
            name: "Legacy Loan",
            kind: .loan,
            openingBalance: -200_000,
            currencyCode: "MYR",
            loanConfig: nil
        )
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 500_000, currencyCode: "MYR")
        let session = try LedgerSession(store: V4MemoryStore(Ledger(accounts: [bank, loan, simpleLoan, unconfiguredLoan], currencyCode: "MYR")))

        let summary = try #require(session.ledger.loanSummary(for: loan.id, asOf: day1, calendar: calendar))
        #expect((48_800...49_000).contains(summary.calculatedMonthlyPayment))
        #expect(summary.nextPaymentInterest == 35_000)
        #expect(summary.nextPaymentPrincipal == summary.scheduledMonthlyPayment - 35_000)
        #expect(summary.estimatedRemainingMonths == 360)
        #expect(summary.estimatedPayoffDate != nil)

        // Two rate updates on the exact same effectiveDate: later entry wins via >= tie-break
        try session.updateLoanRate(accountID: loan.id, newRate: 4.45, effectiveDate: day1, note: "OPR +25bps")
        try session.updateLoanRate(accountID: loan.id, newRate: 4.70, effectiveDate: day1, note: "Corrected same-day rate")
        let afterRate = try #require(session.ledger.loanSummary(for: loan.id, asOf: day1, calendar: calendar))
        #expect(afterRate.currentAnnualRate == 4.70)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.loanConfig?.annualInterestRate == 4.70)

        // Sync balance to bank statement (RM 95,000.00 remaining)
        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 9_500_000, asOf: day1)
        #expect(session.ledger.cashFlowBalance(for: loan.id) == -9_500_000)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.loanConfig?.lastSyncedAt == day1)

        // updateLoanRate promotes .simple loan to .reducingBalance and infers principal
        try session.updateLoanRate(accountID: simpleLoan.id, newRate: 3.90, effectiveDate: day1)
        let promotedSimple = try #require(session.ledger.accounts.first(where: { $0.id == simpleLoan.id })?.loanConfig)
        #expect(promotedSimple.interestMethod == .reducingBalance)
        #expect(promotedSimple.originalPrincipal == 500_000)
        #expect(promotedSimple.annualInterestRate == 3.90)

        // updateLoanRate on nil-config loan with future effectiveDate does not apply newRate until effectiveDate
        let farFuture = Date.now.addingTimeInterval(60 * 60 * 24 * 365)
        try session.updateLoanRate(accountID: unconfiguredLoan.id, newRate: 5.25, effectiveDate: farFuture)
        let promotedNil = try #require(session.ledger.accounts.first(where: { $0.id == unconfiguredLoan.id })?.loanConfig)
        #expect(promotedNil.interestMethod == .reducingBalance)
        #expect(promotedNil.annualInterestRate == 0)
        #expect(promotedNil.annualRate(asOf: farFuture) == 5.25)
    }

    @Test("Transfer-as-Expense: Home, Insights, Cash Flow, Budgets, cross-currency, neutral pair, validation & category cascade")
    func transferAsExpenseFullAccountingAndValidation() throws {
        let calendar = utcCalendar()
        let now = utcDate(2026, 4, 15)
        let bank = Account(name: "CIMB", kind: .bank, openingBalance: 500_000, currencyCode: "MYR")
        let usdBank = Account(name: "USD Bank", kind: .bank, openingBalance: 200_000, currencyCode: "USD")
        let card = Account(name: "Card", kind: .creditCard, currencyCode: "MYR")
        let loan = Account(
            name: "Saga",
            kind: .loan,
            openingBalance: -300_000,
            currencyCode: "MYR",
            countTransfersAsExpense: true,
            transferExpenseCategory: "Bills/Insurance"
        )
        let savings = Account(
            name: "ASB",
            kind: .savings,
            openingBalance: 100_000,
            currencyCode: "MYR",
            countTransfersAsExpense: true,
            transferExpenseCategory: "Other"
        )
        let usdInvestment = Account(
            name: "US ETF",
            kind: .investment,
            openingBalance: 0,
            currencyCode: "USD",
            countTransfersAsExpense: true,
            transferExpenseCategory: "Other"
        )
        let payment = Purchase(
            kind: .transfer,
            title: "Car Payment",
            category: "Transfer",
            accountID: bank.id,
            destinationAccountID: loan.id,
            total: 70_000,
            date: now
        )
        let refund = Purchase(
            kind: .transfer,
            title: "Loan Rebate",
            category: "Transfer",
            accountID: loan.id,
            destinationAccountID: bank.id,
            total: 5_000,
            date: now
        )
        // Neutral transfer between two transfer-as-expense accounts (must NOT affect spent or income)
        let neutralTransfer = Purchase(
            kind: .transfer,
            title: "Loan to Savings",
            category: "Transfer",
            accountID: loan.id,
            destinationAccountID: savings.id,
            total: 12_000,
            date: now
        )
        // Cross-currency transfer into USD investment (100 USD * 4.50 MYR/USD = 450 MYR = 45,000 cents)
        let fxTransfer = Purchase(
            kind: .transfer,
            title: "Buy ETF",
            category: "Transfer",
            accountID: usdBank.id,
            destinationAccountID: usdInvestment.id,
            total: 10_000,
            date: now
        )
        let budget = Budget(category: "Bills", limit: 100_000)
        let initial = Ledger(
            accounts: [bank, usdBank, card, loan, savings, usdInvestment],
            purchases: [payment, refund, neutralTransfer, fxTransfer],
            currencyCode: "MYR",
            exchangeRates: ["USD": 4.5],
            budgets: [budget]
        )
        let session = try LedgerSession(store: V4MemoryStore(initial))

        // Balances remain true transfers
        #expect(session.ledger.cashFlowBalance(for: bank.id) == 435_000)
        #expect(session.ledger.cashFlowBalance(for: loan.id) == -247_000)
        #expect(session.ledger.cashFlowBalance(for: savings.id) == 112_000)

        // Home, Insights, Budgets & Cash Flow reflect 70,000 MYR + 45,000 MYR (FX) = 115,000 spent, 5,000 income; neutral 12,000 excluded
        let insights = session.ledger.monthlyInsights(in: now, asOf: now, calendar: calendar)
        #expect(insights.summary.paid == 115_000)
        #expect(insights.summary.spent == 115_000)
        #expect(insights.summary.income == 5_000)
        let billsCategory = try #require(insights.categories.first(where: { $0.parent == "Bills" }))
        #expect(billsCategory.spent == 70_000)
        #expect(billsCategory.subcategories.first?.fullCategory == "Bills/Insurance")
        #expect(billsCategory.subcategories.first?.name == "Insurance")
        #expect(insights.budgets.first?.spent == 70_000)

        let trend = session.ledger.cashFlowTrend(endingIn: now, months: 3, calendar: calendar)
        let currentMonth = try #require(trend.last)
        #expect(currentMonth.spent == 115_000)
        #expect(currentMonth.income == 5_000)

        let incomeBreakdown = session.ledger.incomeCategoryBreakdown(for: insights.summary)
        #expect(incomeBreakdown.count == 1)
        #expect(incomeBreakdown.first?.parent == "Transfer")
        #expect(incomeBreakdown.first?.spent == 5_000)
        #expect(incomeBreakdown.first?.shareOfTotal == 1.0)

        // setAccountTransferAsExpense canonicalizes category and rejects .bank / .creditCard
        try session.setAccountTransferAsExpense(true, category: "bills/insurance", id: savings.id)
        #expect(session.ledger.accounts.first(where: { $0.id == savings.id })?.transferExpenseCategory == "Bills/Insurance")
        #expect(throws: LedgerError.self) {
            try session.setAccountTransferAsExpense(true, category: "Bills", id: bank.id)
        }
        #expect(throws: LedgerError.self) {
            try session.setAccountTransferAsExpense(true, category: "Bills", id: card.id)
        }

        // Renaming expense category group & subcategory cascades onto account.transferExpenseCategory
        let billsGroup = try #require(session.ledger.categories.first(where: { $0.kind == .expense && $0.name == "Bills" }))
        try session.renameSubcategory(from: "Insurance", to: "Car Loan", inGroupID: billsGroup.id)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.transferExpenseCategory == "Bills/Car Loan")

        try session.updateCategoryGroup(id: billsGroup.id, name: "Commitments", icon: billsGroup.icon)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.transferExpenseCategory == "Commitments/Car Loan")

        let afterRename = session.ledger.monthlyInsights(in: now, asOf: now, calendar: calendar)
        #expect(afterRename.categories.first(where: { $0.parent == "Commitments" })?.subcategories.first?.fullCategory == "Commitments/Car Loan")
        #expect(afterRename.budgets.first?.budget.category == "Commitments")
        #expect(afterRename.budgets.first?.spent == 70_000)
    }

    @Test("Balance History excludes includeInTotals == false from aggregate and excludes held card installments from Net Worth/Debt")
    func balanceHistoryIncludeInTotalsAndBilledDebtOnly() throws {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 5, 10)
        let mainBank = Account(
            name: "Main Bank",
            kind: .bank,
            openingBalance: 100_000,
            currencyCode: "MYR",
            includeInTotals: true,
            openedAt: utcDate(2026, 1, 1)
        )
        let card = Account(
            name: "Credit Card",
            kind: .creditCard,
            openingBalance: -20_000, // RM 200 billed
            currencyCode: "MYR",
            includeInTotals: true,
            openedAt: utcDate(2026, 1, 1)
        )
        let excludedSavings = Account(
            name: "Company Float",
            kind: .savings,
            openingBalance: 250_000,
            currencyCode: "MYR",
            includeInTotals: false,
            openedAt: utcDate(2026, 1, 1)
        )
        let heldPlan = RecurringSchedule(
            scheduleType: .installment,
            kind: .expense,
            title: "Phone",
            category: "Other",
            accountID: card.id,
            amount: 10_000,
            cadence: .monthly,
            anchorDay: 1,
            nextDueDate: asOf,
            totalInstallments: 12,
            completedInstallments: 2,
            isActive: true
        )
        let ledger = Ledger(accounts: [mainBank, card, excludedSavings], schedules: [heldPlan], currencyCode: "MYR")
        try ledger.validate()

        // Held installment is RM 1,000 (100_000 cents), NOT subtracted from Net Worth or added to Debt
        #expect(ledger.totalHeldInstallmentsInBaseCurrency() == 100_000)

        let aggregate = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: calendar)
        let currentAggregate = try #require(aggregate.points[safe: aggregate.currentPeriodIndex])
        // Net Worth = 100,000 (bank) - 20,000 (billed card) = 80,000 (excludes Company Float & held installments)
        #expect(currentAggregate.primaryValue == 80_000)
        #expect(currentAggregate.value(for: .available) == 100_000)
        #expect(currentAggregate.value(for: .debt) == 20_000)

        let singleExcluded = ledger.balanceHistory(accountID: excludedSavings.id, granularity: .month, asOf: asOf, calendar: calendar)
        let currentExcluded = try #require(singleExcluded.points[safe: singleExcluded.currentPeriodIndex])
        #expect(currentExcluded.primaryValue == 250_000)
    }

    @Test("Disableable categories, disabled subcategory rename/delete & keepHistory deletion removing attached Budget")
    func disableAndNonDestructiveDeleteCategories() throws {
        let bank = Account(name: "Bank", kind: .bank, currencyCode: "MYR")
        let japan = CategoryGroupDefinition(kind: .expense, name: "Japan", icon: "airplane", subcategories: ["Ramen", "Rail", "Unused"])
        let food = CategoryGroupDefinition(kind: .expense, name: "Food", icon: "fork.knife", subcategories: ["Lunch", "Dinner"])
        let salary = CategoryGroupDefinition(kind: .income, name: "Salary", icon: "banknote.fill")
        let txnGroup = Purchase(kind: .expense, title: "Tokyo", category: "Japan", accountID: bank.id, total: 3_500, date: .now)
        let txnSub = Purchase(kind: .expense, title: "Ichiran", category: "Japan/Ramen", accountID: bank.id, total: 2_000, date: .now)
        let japanBudget = Budget(category: "Japan", limit: 50_000)
        let initial = Ledger(
            accounts: [bank],
            purchases: [txnGroup, txnSub],
            currencyCode: "MYR",
            categories: [food, japan, salary],
            budgets: [japanBudget]
        )
        let session = try LedgerSession(store: V4MemoryStore(initial))

        // Disable subcategory, then rename it -> disabledSubcategories stays valid
        try session.setSubcategoryDisabled(true, name: "Lunch", inGroupID: food.id)
        #expect(session.ledger.categories.first(where: { $0.id == food.id })?.isSubcategoryDisabled("Lunch") == true)
        try session.renameSubcategory(from: "Lunch", to: "Midday", inGroupID: food.id)
        let foodAfterRename = try #require(session.ledger.categories.first(where: { $0.id == food.id }))
        #expect(foodAfterRename.isSubcategoryDisabled("Midday") == true)
        #expect(foodAfterRename.enabledSubcategories == ["Dinner"])

        // Disable Japan group, then delete unused subcategory ("Unused") with keepHistory: false, replacement: nil
        try session.setCategoryGroupDisabled(true, id: japan.id)
        #expect(session.ledger.categories.first(where: { $0.id == japan.id })?.isDisabled == true)
        try session.deleteSubcategory("Unused", inGroupID: japan.id, replacement: nil, keepHistory: false)
        #expect(session.ledger.categories.first(where: { $0.id == japan.id })?.subcategories.contains("Unused") == false)

        // Cannot disable the last enabled expense or income category
        #expect(throws: LedgerError.self) {
            try session.setCategoryGroupDisabled(true, id: food.id)
        }
        #expect(throws: LedgerError.self) {
            try session.setCategoryGroupDisabled(true, id: salary.id)
        }

        // Cannot delete with replacement pointing to a disabled subcategory
        #expect(throws: LedgerError.self) {
            try session.deleteSubcategory("Ramen", inGroupID: japan.id, replacement: "Food/Midday", keepHistory: false)
        }

        // Non-destructive delete preserves historical labels AND removes attached Budget so validate() succeeds
        try session.deleteSubcategory("Ramen", inGroupID: japan.id, keepHistory: true)
        #expect(session.ledger.purchases.first(where: { $0.id == txnSub.id })?.category == "Japan/Ramen")

        try session.deleteCategoryGroup(id: japan.id, keepHistory: true)
        #expect(session.ledger.categories.contains(where: { $0.id == japan.id }) == false)
        #expect(session.ledger.budgets.contains(where: { $0.id == japanBudget.id }) == false)
        #expect(session.ledger.purchases.first(where: { $0.id == txnGroup.id })?.category == "Japan")
        #expect(session.ledger.purchases.first(where: { $0.id == txnSub.id })?.category == "Japan/Ramen")
        try session.ledger.validate()
    }

    @Test("Account group reordering persists and validates completeness")
    func reorderAccountGroups() throws {
        let session = try LedgerSession(store: V4MemoryStore(
            Ledger(accounts: [Account(name: "Cash", kind: .cash, currencyCode: "MYR")], currencyCode: "MYR")
        ))
        let customOrder: [AccountKind] = [.creditCard, .bank, .cash, .wallet, .savings, .investment, .loan]
        try session.reorderAccountGroups(customOrder)
        #expect(session.ledger.accountGroupOrder == customOrder)

        #expect(throws: LedgerError.self) {
            try session.reorderAccountGroups([.cash, .bank])
        }
        #expect(throws: LedgerError.self) {
            try session.reorderAccountGroups([.cash, .cash, .wallet, .savings, .investment, .creditCard, .loan])
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

@Suite("v4.1 Application — Loan auto-interest: Sync Balance idempotency, balances & Balance History parity")
struct V4LoanAutoInterestSessionTests {
    private func accrualLoan(
        id: UUID = UUID(),
        openingBalance: Int64 = -14_337_500,
        startDate: Date = utcDate(2026, 5, 4),
        accrual: LoanInterestAccrual = .dailyRest,
        billingDay: Int? = 3
    ) -> Account {
        Account(
            id: id,
            name: "Mortgage",
            kind: .loan,
            openingBalance: openingBalance,
            currencyCode: "MYR",
            loanConfig: LoanConfig(
                interestMethod: .reducingBalance,
                originalPrincipal: 14_337_500,
                tenureMonths: 420,
                annualInterestRate: 4.25,
                startDate: startDate,
                interestAccrual: accrual,
                interestBillingDay: billingDay
            ),
            openedAt: startDate
        )
    }

    private func payment(from bank: Account, to loan: Account, cents: Int64, on date: Date) -> Purchase {
        Purchase(
            kind: .transfer,
            title: "Instalment",
            category: "Transfer",
            accountID: bank.id,
            destinationAccountID: loan.id,
            total: cents,
            date: date
        )
    }

    @Test("Sync Balance re-anchors idempotently: exact target, zero unbilled, no double counting afterwards")
    func syncBalanceReanchorsIdempotently() throws {
        let calendar = utcCalendar()
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 5_000_000, currencyCode: "MYR")
        let loan = accrualLoan()
        let syncDate = utcDate(2026, 8, 20)
        let earlyPayment = payment(from: bank, to: loan, cents: 65_700, on: utcDate(2026, 8, 10))
        let sameDayPayment = payment(from: bank, to: loan, cents: 65_700, on: utcDate(2026, 8, 20, hour: 9))
        let session = try LedgerSession(store: V4MemoryStore(
            Ledger(accounts: [bank, loan], purchases: [earlyPayment, sameDayPayment], currencyCode: "MYR")
        ))

        // Sync on a non-billing day to a RM 130,000.00 statement balance.
        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 13_000_000, asOf: syncDate)
        #expect(session.ledger.balance(for: loan.id, asOf: syncDate) == -13_000_000)
        let afterSync = try #require(session.ledger.loanAccrualState(for: loan.id, asOf: syncDate, calendar: calendar))
        #expect(afterSync.unbilledDays == 0)
        #expect(afterSync.unbilledInterestCents == 0)
        #expect(afterSync.totalCapitalizedInterestCents == 0)
        #expect(afterSync.capitalizedEvents.isEmpty)
        #expect(afterSync.totalOutstandingCents == 13_000_000)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.loanConfig?.lastSyncedAt == syncDate)

        // Syncing again to the same figure is a no-op on the anchor and the balance.
        let openingAfterFirst = try #require(session.ledger.accounts.first(where: { $0.id == loan.id })?.openingBalance)
        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 13_000_000, asOf: syncDate)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.openingBalance == openingAfterFirst)
        #expect(session.ledger.balance(for: loan.id, asOf: syncDate) == -13_000_000)

        // Five days later: Aug 20…24 accrue (5 days × RM 15.14), nothing is counted twice.
        let aug25 = utcDate(2026, 8, 25)
        let unbilled = try #require(session.ledger.loanAccrualState(for: loan.id, asOf: aug25, calendar: calendar))
        #expect(unbilled.unbilledDays == 5)
        #expect(unbilled.unbilledInterestCents == 7_568)
        #expect(session.ledger.balance(for: loan.id, asOf: aug25) == -13_007_568)

        // Billing day: the Aug 20 … Sep 3 cycle (15 days) is capitalized and the unbilled counter resets.
        let sep3 = utcDate(2026, 9, 3)
        let billed = try #require(session.ledger.loanAccrualState(for: loan.id, asOf: sep3, calendar: calendar))
        #expect(billed.unbilledDays == 0)
        #expect(billed.capitalizedEvents.map(\.capitalizedInterestCents) == [22_705])
        #expect(session.ledger.balance(for: loan.id, asOf: sep3) == -13_022_705)

        // A payment recorded after the sync reduces what is owed from its own day.
        try session.savePurchase(payment(from: bank, to: loan, cents: 100_000, on: utcDate(2026, 8, 22)))
        #expect(session.ledger.balance(for: loan.id, asOf: syncDate) == -13_000_000)
        #expect(session.ledger.balance(for: loan.id, asOf: aug25) == -12_907_534)

        // Re-syncing mid-cycle snaps to the new figure exactly and restarts accrual from that day.
        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 12_900_000, asOf: aug25)
        #expect(session.ledger.balance(for: loan.id, asOf: aug25) == -12_900_000)
        let resynced = try #require(session.ledger.loanAccrualState(for: loan.id, asOf: aug25, calendar: calendar))
        #expect(resynced.unbilledDays == 0)
        #expect(resynced.unbilledInterestCents == 0)
        #expect(resynced.anchorDate == aug25)
    }

    @Test("Loan summary and balance agree: remaining principal equals total outstanding including accrued interest")
    func summaryAndBalanceIncludeAccruedInterest() throws {
        let calendar = utcCalendar()
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 5_000_000, currencyCode: "MYR")
        let loan = accrualLoan(openingBalance: -14_337_500)
        let ledger = Ledger(
            accounts: [bank, loan],
            purchases: [payment(from: bank, to: loan, cents: 65_700, on: utcDate(2026, 6, 3))],
            currencyCode: "MYR"
        )
        try ledger.validate()
        let asOf = utcDate(2026, 6, 20)

        let summary = try #require(ledger.loanSummary(for: loan.id, asOf: asOf, calendar: calendar))
        let state = try #require(summary.accrualState)
        #expect(state.totalCapitalizedInterestCents > 0)
        #expect(state.unbilledInterestCents > 0)
        #expect(summary.remainingPrincipal == state.totalOutstandingCents)
        #expect(-ledger.balance(for: loan.id, asOf: asOf) == summary.remainingPrincipal)
        #expect(ledger.cashFlowBalance(for: loan.id, through: asOf) == -14_337_500 + 65_700)

        // Accrual off keeps the legacy cash-flow-only behaviour.
        let manual = accrualLoan(accrual: .off, billingDay: nil)
        let manualLedger = Ledger(accounts: [bank, manual], currencyCode: "MYR")
        #expect(manualLedger.loanAccrualState(for: manual.id, asOf: asOf, calendar: calendar) == nil)
        #expect(manualLedger.balance(for: manual.id, asOf: asOf) == -14_337_500)
        #expect(manualLedger.loanSummary(for: manual.id, asOf: asOf, calendar: calendar)?.accrualState == nil)
    }

    @Test("Balance History debt points include capitalized interest and the current point matches the live balance")
    func balanceHistoryParity() throws {
        let calendar = utcCalendar()
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 5_000_000, currencyCode: "MYR", openedAt: utcDate(2026, 5, 4))
        let loan = accrualLoan()
        var purchases: [Purchase] = []
        for month in [6, 7, 9, 10, 11, 12] {
            purchases.append(payment(from: bank, to: loan, cents: 65_700, on: utcDate(2026, month, 3)))
        }
        purchases.append(payment(from: bank, to: loan, cents: 65_800, on: utcDate(2026, 8, 3)))
        purchases.append(payment(from: bank, to: loan, cents: 65_700, on: utcDate(2026, 10, 2)))
        purchases.append(payment(from: bank, to: loan, cents: 147_500, on: utcDate(2026, 7, 4)))
        let ledger = Ledger(accounts: [bank, loan], purchases: purchases, currencyCode: "MYR")
        try ledger.validate()
        let asOf = utcDate(2026, 12, 17)

        let series = ledger.balanceHistory(accountID: loan.id, granularity: .month, asOf: asOf, calendar: calendar)
        let current = try #require(series.points[safe: series.currentPeriodIndex])
        #expect(current.primaryValue == ledger.balance(for: loan.id, asOf: asOf, calendar: calendar))
        #expect(current.primaryValue == -14_038_504) // includes RM 212.18 unbilled accrual

        // Every prior month-end point matches balance(for:asOf:calendar:) to the exact cent (capitalized + unbilled).
        for back in 1...6 {
            let point = try #require(series.points[safe: series.currentPeriodIndex - back])
            let pointEnd = point.interval.end.addingTimeInterval(-1)
            #expect(point.primaryValue == ledger.balance(for: loan.id, asOf: pointEnd, calendar: calendar))
        }

        // Combined Net Worth / Debt use the same live total outstanding.
        let aggregate = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: calendar)
        let aggregateCurrent = try #require(aggregate.points[safe: aggregate.currentPeriodIndex])
        #expect(aggregateCurrent.value(for: .debt) == 14_038_504)
        #expect(aggregateCurrent.primaryValue == ledger.balance(for: bank.id, asOf: asOf, calendar: calendar) + ledger.balance(for: loan.id, asOf: asOf, calendar: calendar))
    }

    @Test("updateLoanRate seeds baseline rate so prior daily-rest cycles are never repriced retroactively")
    func updateLoanRateDoesNotRepricePastCycles() throws {
        let calendar = utcCalendar()
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 5_000_000, currencyCode: "MYR")
        let loan = accrualLoan(openingBalance: -10_000_000, startDate: utcDate(2026, 5, 4), billingDay: 3)
        let session = try LedgerSession(store: V4MemoryStore(Ledger(accounts: [bank, loan], currencyCode: "MYR")))

        let beforeUpdate = try #require(session.ledger.loanAccrualState(for: loan.id, asOf: utcDate(2026, 8, 3), calendar: calendar))
        let junChargeBefore = try #require(beforeUpdate.capitalizedEvents.first?.capitalizedInterestCents)
        let julChargeBefore = try #require(beforeUpdate.capitalizedEvents.dropFirst().first?.capitalizedInterestCents)

        // Apply an OPR rate hike effective 2026-07-15 via session.updateLoanRate
        try session.updateLoanRate(accountID: loan.id, newRate: 5.0, effectiveDate: utcDate(2026, 7, 15), note: "OPR +100bps")

        let afterUpdate = try #require(session.ledger.loanAccrualState(for: loan.id, asOf: utcDate(2026, 8, 3), calendar: calendar))
        // Jun & Jul cycles (before Jul 15) MUST remain identical!
        #expect(afterUpdate.capitalizedEvents[0].capitalizedInterestCents == junChargeBefore)
        #expect(afterUpdate.capitalizedEvents[1].capitalizedInterestCents == julChargeBefore)
        // Aug 3 cycle (Jul 4..14 @ 4.0%, Jul 15..Aug 3 @ 5.0%) MUST be strictly higher than before!
        #expect(afterUpdate.capitalizedEvents[2].capitalizedInterestCents > beforeUpdate.capitalizedEvents[2].capitalizedInterestCents)
    }

    @Test("Live balance(for:) matches loanSummary and the Balance History current point for a now-relative loan")
    func liveBalanceParityAtNow() throws {
        let now = Date.now
        let start = Calendar.current.date(byAdding: .day, value: -45, to: now) ?? now
        let billingDay = Calendar.current.component(.day, from: Calendar.current.date(byAdding: .day, value: -10, to: now) ?? now)
        let loan = Account(
            name: "Mortgage",
            kind: .loan,
            openingBalance: -5_000_000,
            currencyCode: "MYR",
            loanConfig: LoanConfig(
                interestMethod: .reducingBalance,
                originalPrincipal: 5_000_000,
                tenureMonths: 120,
                annualInterestRate: 3.65,
                startDate: start,
                interestAccrual: .dailyRest,
                interestBillingDay: billingDay
            ),
            openedAt: start
        )
        let ledger = Ledger(accounts: [loan], currencyCode: "MYR")
        try ledger.validate()
        let summary = try #require(ledger.loanSummary(for: loan.id))
        let state = try #require(summary.accrualState)
        #expect(state.totalCapitalizedInterestCents + state.unbilledInterestCents > 0)
        #expect(ledger.balance(for: loan.id) == -summary.remainingPrincipal)
        let series = ledger.balanceHistory(accountID: loan.id, granularity: .month)
        let current = try #require(series.points[safe: series.currentPeriodIndex])
        #expect(current.primaryValue == ledger.balance(for: loan.id))
    }

    @Test("Saving a non-reducing loan strips auto-interest; the ledger rejects accrual on simple / flat-rate configs")
    func saveStripsAccrualOutsideReducingBalance() throws {
        let flat = Account(
            name: "Car Loan",
            kind: .loan,
            openingBalance: -3_000_000,
            currencyCode: "MYR",
            loanConfig: LoanConfig(
                interestMethod: .flatRate, originalPrincipal: 3_000_000, tenureMonths: 60,
                annualInterestRate: 3.0, interestAccrual: .dailyRest, interestBillingDay: 5
            )
        )
        let session = try LedgerSession(store: V4MemoryStore(Ledger(currencyCode: "MYR")))
        try session.saveAccount(flat)
        let saved = try #require(session.ledger.accounts.first(where: { $0.id == flat.id })?.loanConfig)
        #expect(saved.interestAccrual == .off)
        #expect(saved.interestBillingDay == nil)
        try session.ledger.validate()

        #expect(throws: LedgerError.self) {
            try Ledger(accounts: [flat], currencyCode: "MYR").validate()
        }
    }
}
