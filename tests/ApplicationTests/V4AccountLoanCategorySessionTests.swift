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
            budgets: [japanBudget],
            categories: [food, japan, salary]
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
