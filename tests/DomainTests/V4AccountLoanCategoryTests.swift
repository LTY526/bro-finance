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

@Suite("v4 Accounts, Loans, Credit Cards, Transfer-as-Expense & Categories")
struct V4AccountLoanCategoryTests {
    @Test("Reducing balance loan calculates PMT, next interest/principal split, rate updates with same-day tie-break and balance sync")
    func reducingBalanceLoanLifecycle() throws {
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
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 500_000, currencyCode: "MYR")
        let session = try LedgerSession(store: V4MemoryStore(Ledger(accounts: [bank, loan], currencyCode: "MYR")))

        let summary = try #require(session.ledger.loanSummary(for: loan.id, asOf: day1, calendar: calendar))
        // RM 100k @ 4.20% over 360 months -> ~RM 489.02/mo (48902 cents)
        #expect((48_800...49_000).contains(summary.calculatedMonthlyPayment))
        // Month 1 interest = 100,000 * 0.042 / 12 = RM 350.00 (35000 cents)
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
    }

    @Test("Reducing balance negative amortization returns nil payoff date and guards overflow / zero rate")
    func reducingBalanceNegativeAmortizationAndEdgeCases() throws {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 6, 1)

        // Payment RM 200 < monthly interest RM 500 (RM 100k @ 6%) -> negative amortization
        let negAmConfig = LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: 10_000_000,
            tenureMonths: 360,
            annualInterestRate: 6.0,
            monthlyPaymentOverride: 20_000
        )
        let negAmSummary = LoanCalculator.calculate(
            config: negAmConfig,
            currentBalanceCents: -10_000_000,
            asOf: asOf,
            calendar: calendar
        )
        #expect(negAmSummary.nextPaymentInterest == 50_000)
        #expect(negAmSummary.nextPaymentPrincipal == 0)
        #expect(negAmSummary.estimatedRemainingMonths == 0)
        #expect(negAmSummary.estimatedPayoffDate == nil)

        // Zero interest rate reduces to principal / tenure
        let zeroRatePMT = LoanCalculator.reducingBalanceMonthlyPayment(
            principal: 120_000,
            annualRatePercent: 0,
            tenureMonths: 12
        )
        #expect(zeroRatePMT == 10_000)

        // Extreme rate/tenure where pow(1 + r, n) overflows Double.infinity stays finite
        let extremePMT = LoanCalculator.reducingBalanceMonthlyPayment(
            principal: 100_000,
            annualRatePercent: 100.0,
            tenureMonths: 10_000
        )
        #expect(extremePMT > 0)

        // Duplicate rate change ID is rejected by LoanConfig.validate()
        let duplicateID = UUID()
        let badLoan = LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: 100_000,
            tenureMonths: 12,
            annualInterestRate: 5.0,
            rateHistory: [
                LoanRateChange(id: duplicateID, effectiveDate: asOf, annualInterestRate: 5.0),
                LoanRateChange(id: duplicateID, effectiveDate: asOf, annualInterestRate: 5.5)
            ]
        )
        #expect(throws: LedgerError.self) {
            try badLoan.validate()
        }
    }

    @Test("Flat rate Rule of 78 car loan calculates total repayable, front-loaded interest, manual override and past-tenure 0 interest")
    func flatRateRuleOf78Loan() throws {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 3, 1)

        let car = Account(
            name: "Saga",
            kind: .loan,
            openingBalance: -3_465_000,
            currencyCode: "MYR",
            loanConfig: LoanConfig(
                interestMethod: .flatRate,
                originalPrincipal: 3_000_000, // RM 30,000
                tenureMonths: 60, // 5 years
                annualInterestRate: 3.10, // 3.10% flat -> RM 4,650 total interest
                paidInstallments: 0
            )
        )
        let summary = LoanCalculator.calculate(
            config: try #require(car.loanConfig),
            currentBalanceCents: car.openingBalance,
            asOf: asOf,
            calendar: calendar
        )
        #expect(summary.totalInterest == 465_000)
        #expect(summary.totalRepayable == 3_465_000)
        #expect(summary.calculatedMonthlyPayment == 57_750)
        // Rule of 78 month 1 interest = 4650 * 60 / 1830 = RM 152.46
        #expect(summary.nextPaymentInterest == 15_246)
        #expect(summary.estimatedRemainingMonths == 60)
        #expect(summary.estimatedPayoffDate != nil)

        // Past tenure (paidInstallments >= tenureMonths) allocates 0 interest
        let pastTenureConfig = LoanConfig(
            interestMethod: .flatRate,
            originalPrincipal: 3_000_000,
            tenureMonths: 60,
            annualInterestRate: 3.10,
            monthlyPaymentOverride: 60_000,
            paidInstallments: 60
        )
        let pastSummary = LoanCalculator.calculate(
            config: pastTenureConfig,
            currentBalanceCents: -120_000,
            asOf: asOf,
            calendar: calendar
        )
        #expect(pastSummary.scheduledMonthlyPayment == 60_000)
        #expect(pastSummary.nextPaymentInterest == 0)
        #expect(pastSummary.nextPaymentPrincipal == 60_000)
        #expect(pastSummary.estimatedRemainingMonths == 2)
    }

    @Test("Credit card tracks held installment amount, available limit, dayOfMonth and daysAfterStatement(45) lookback")
    func creditCardHeldInstallmentsAndDueDates() throws {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 3, 5) // 2026 is non-leap: Jan 25 + 45 days = Mar 11 (>= Mar 5)

        let card = Account(
            name: "UOB One",
            kind: .creditCard,
            openingBalance: -50_000, // RM 500 billed
            currencyCode: "MYR",
            creditCardConfig: CreditCardConfig(
                creditLimit: 500_000, // RM 5,000 limit
                statementDay: 25,
                dueDateRule: .daysAfterStatement(45)
            )
        )
        let excludedCard = Account(
            name: "Corporate Card",
            kind: .creditCard,
            openingBalance: -10_000,
            currencyCode: "MYR",
            includeInTotals: false
        )
        let schedule = RecurringSchedule(
            scheduleType: .installment,
            kind: .expense,
            title: "iPhone",
            category: "Other",
            accountID: card.id,
            amount: 14_997,
            cadence: .monthly,
            anchorDay: 3,
            nextDueDate: asOf,
            totalInstallments: 36,
            completedInstallments: 29,
            isActive: true
        )
        let excludedSchedule = RecurringSchedule(
            scheduleType: .installment,
            kind: .expense,
            title: "Laptop",
            category: "Other",
            accountID: excludedCard.id,
            amount: 50_000,
            cadence: .monthly,
            anchorDay: 3,
            nextDueDate: asOf,
            totalInstallments: 12,
            completedInstallments: 2,
            isActive: true
        )
        let ledger = Ledger(accounts: [card, excludedCard], schedules: [schedule, excludedSchedule], currencyCode: "MYR")
        try ledger.validate()

        // 7 remaining * 14997 = 104,979 cents; excluded card does not count in totalHeldInstallmentsInBaseCurrency
        #expect(ledger.heldInstallmentAmount(for: card.id) == 104_979)
        #expect(ledger.totalHeldInstallmentsInBaseCurrency() == 104_979)

        let status = try #require(ledger.creditCardStatus(for: card.id, asOf: asOf, calendar: calendar))
        #expect(status.usedCents == 50_000)
        #expect(status.heldInstallmentsCents == 104_979)
        #expect(status.availableLimitCents == Int64(345_021))
        // Statement day 25 on Mar 5 -> next statement is Mar 25
        #expect(status.nextStatementDate == utcDate(2026, 3, 25, hour: 0))
        // Jan 25 + 45 days = Mar 11 (requires -2 month offset lookback!)
        #expect(status.nextDueDate == utcDate(2026, 3, 11, hour: 0))

        // dayOfMonth clamps 31 to Feb 28
        let fixedDueCard = Account(
            name: "Fixed Card",
            kind: .creditCard,
            currencyCode: "MYR",
            creditCardConfig: CreditCardConfig(dueDateRule: .dayOfMonth(31))
        )
        let fixedStatus = CreditCardCalculator.status(
            account: fixedDueCard,
            balanceCents: 0,
            heldInstallmentsCents: 0,
            asOf: utcDate(2026, 2, 10),
            calendar: calendar
        )
        #expect(fixedStatus.nextDueDate == utcDate(2026, 2, 28, hour: 0))

        // daysAfterStatement without statementDay fails validation
        let invalidCC = CreditCardConfig(creditLimit: 100_000, statementDay: nil, dueDateRule: .daysAfterStatement(20))
        #expect(throws: LedgerError.self) {
            try invalidCC.validate()
        }
    }

    @Test("Transfer-as-Expense integrates with Home, Insights subcategories, Budgets and cascades category renames")
    func transferAsExpenseAccountingAndCategoryCascade() throws {
        let calendar = utcCalendar()
        let now = utcDate(2026, 4, 15)
        let bank = Account(name: "CIMB", kind: .bank, openingBalance: 500_000, currencyCode: "MYR")
        let loan = Account(
            name: "Saga",
            kind: .loan,
            openingBalance: -300_000,
            currencyCode: "MYR",
            countTransfersAsExpense: true,
            transferExpenseCategory: "Bills/Insurance"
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
        let budget = Budget(category: "Bills", limit: 100_000)
        let initial = Ledger(accounts: [bank, loan], purchases: [payment, refund], currencyCode: "MYR", budgets: [budget])
        let session = try LedgerSession(store: V4MemoryStore(initial))

        // Account balances reflect transfers (bank: 500k - 70k + 5k = 435k; loan: -300k + 70k - 5k = -235k)
        #expect(session.ledger.cashFlowBalance(for: bank.id) == 435_000)
        #expect(session.ledger.cashFlowBalance(for: loan.id) == -235_000)

        // Home summary, Insights breakdown (including subcategory fullCategory!) & Bills budget all reflect Transfer-as-Expense
        let insights = session.ledger.monthlyInsights(in: now, asOf: now, calendar: calendar)
        #expect(insights.summary.paid == 70_000)
        #expect(insights.summary.spent == 70_000)
        #expect(insights.summary.income == 5_000)
        let billsCategory = try #require(insights.categories.first)
        #expect(billsCategory.parent == "Bills")
        #expect(billsCategory.spent == 70_000)
        #expect(billsCategory.subcategories.first?.fullCategory == "Bills/Insurance")
        #expect(billsCategory.subcategories.first?.name == "Insurance")
        #expect(insights.budgets.first?.spent == 70_000)

        // Renaming the expense category group and subcategory cascades onto account.transferExpenseCategory
        let billsGroup = try #require(session.ledger.categories.first(where: { $0.kind == .expense && $0.name == "Bills" }))
        try session.renameSubcategory(from: "Insurance", to: "Car Loan", inGroupID: billsGroup.id)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.transferExpenseCategory == "Bills/Car Loan")

        try session.updateCategoryGroup(id: billsGroup.id, name: "Commitments", icon: billsGroup.icon)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.transferExpenseCategory == "Commitments/Car Loan")

        let afterRename = session.ledger.monthlyInsights(in: now, asOf: now, calendar: calendar)
        #expect(afterRename.categories.first?.parent == "Commitments")
        #expect(afterRename.categories.first?.subcategories.first?.fullCategory == "Commitments/Car Loan")
        #expect(afterRename.budgets.first?.budget.category == "Commitments")
        #expect(afterRename.budgets.first?.spent == 70_000)
    }

    @Test("includeInTotals false is excluded from aggregate Balance History but preserved in single-account history")
    func includeInTotalsBalanceHistoryFiltering() throws {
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
        let excludedSavings = Account(
            name: "Company Float",
            kind: .savings,
            openingBalance: 250_000,
            currencyCode: "MYR",
            includeInTotals: false,
            openedAt: utcDate(2026, 1, 1)
        )
        let ledger = Ledger(accounts: [mainBank, excludedSavings], currencyCode: "MYR")
        try ledger.validate()

        let aggregate = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: asOf, calendar: calendar)
        let currentAggregate = try #require(aggregate.points[safe: aggregate.currentPeriodIndex])
        #expect(currentAggregate.primaryValue == 100_000)

        let singleExcluded = ledger.balanceHistory(accountID: excludedSavings.id, granularity: .month, asOf: asOf, calendar: calendar)
        let currentExcluded = try #require(singleExcluded.points[safe: singleExcluded.currentPeriodIndex])
        #expect(currentExcluded.primaryValue == 250_000)
    }

    @Test("Disableable categories, disabledSubcategories validation and keepHistory non-destructive deletion")
    func disableAndNonDestructiveDeleteCategories() throws {
        let bank = Account(name: "Bank", kind: .bank, currencyCode: "MYR")
        let japan = CategoryGroupDefinition(kind: .expense, name: "Japan", icon: "airplane", subcategories: ["Ramen", "Rail"])
        let food = CategoryGroupDefinition(kind: .expense, name: "Food", icon: "fork.knife", subcategories: ["Lunch", "Dinner"])
        let salary = CategoryGroupDefinition(kind: .income, name: "Salary", icon: "banknote.fill")
        let txnGroup = Purchase(kind: .expense, title: "Tokyo", category: "Japan", accountID: bank.id, total: 3_500, date: .now)
        let txnSub = Purchase(kind: .expense, title: "Ichiran", category: "Japan/Ramen", accountID: bank.id, total: 2_000, date: .now)
        let initial = Ledger(accounts: [bank], purchases: [txnGroup, txnSub], currencyCode: "MYR", categories: [food, japan, salary])
        let session = try LedgerSession(store: V4MemoryStore(initial))

        // Disable subcategory & group
        try session.setSubcategoryDisabled(true, name: "Lunch", inGroupID: food.id)
        #expect(session.ledger.categories.first(where: { $0.id == food.id })?.isSubcategoryDisabled("Lunch") == true)
        #expect(session.ledger.categories.first(where: { $0.id == food.id })?.enabledSubcategories == ["Dinner"])

        try session.setCategoryGroupDisabled(true, id: japan.id)
        #expect(session.ledger.categories.first(where: { $0.id == japan.id })?.isDisabled == true)

        // Cannot disable the last enabled expense or income category
        #expect(throws: LedgerError.self) {
            try session.setCategoryGroupDisabled(true, id: food.id)
        }
        #expect(throws: LedgerError.self) {
            try session.setCategoryGroupDisabled(true, id: salary.id)
        }

        // Cannot delete with replacement pointing to a disabled subcategory
        #expect(throws: LedgerError.self) {
            try session.deleteSubcategory("Ramen", inGroupID: japan.id, replacement: "Food/Lunch", keepHistory: false)
        }

        // Invalid disabledSubcategories (unknown or duplicate case-insensitively) fail Ledger.validate()
        let invalidUnknownSub = CategoryGroupDefinition(
            kind: .expense,
            name: "Bad1",
            icon: "tag",
            subcategories: ["A"],
            disabledSubcategories: ["Missing"]
        )
        #expect(throws: LedgerError.self) {
            try Ledger(accounts: [bank], currencyCode: "MYR", categories: [food, invalidUnknownSub, salary]).validate()
        }
        let invalidDupSub = CategoryGroupDefinition(
            kind: .expense,
            name: "Bad2",
            icon: "tag",
            subcategories: ["Coffee"],
            disabledSubcategories: ["Coffee", "coffee"]
        )
        #expect(throws: LedgerError.self) {
            try Ledger(accounts: [bank], currencyCode: "MYR", categories: [food, invalidDupSub, salary]).validate()
        }

        // Non-destructive delete of subcategory & group preserves historical labels untouched
        try session.deleteSubcategory("Ramen", inGroupID: japan.id, keepHistory: true)
        #expect(session.ledger.purchases.first(where: { $0.id == txnSub.id })?.category == "Japan/Ramen")

        try session.deleteCategoryGroup(id: japan.id, keepHistory: true)
        #expect(session.ledger.categories.contains(where: { $0.id == japan.id }) == false)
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

    @Test("Backward-compatible JSON decode of v2 ledger without v4 keys")
    func backwardCompatibleDecodeOfV2Ledger() throws {
        let accountID = UUID()
        let expenseCatID = UUID()
        let incomeCatID = UUID()
        let v2JSON = """
        {
          "currencyCode": "MYR",
          "monthStartDay": 1,
          "exchangeRates": {},
          "accounts": [
            {
              "id": "\(accountID.uuidString)",
              "name": "Maybank",
              "kind": "bank",
              "openingBalance": 150000,
              "currencyCode": "MYR"
            }
          ],
          "purchases": [],
          "schedules": [],
          "budgets": [],
          "categories": [
            {
              "id": "\(expenseCatID.uuidString)",
              "kind": "expense",
              "name": "Food",
              "icon": "fork.knife",
              "subcategories": ["Lunch", "Dinner"]
            },
            {
              "id": "\(incomeCatID.uuidString)",
              "kind": "income",
              "name": "Salary",
              "icon": "banknote.fill",
              "subcategories": []
            }
          ]
        }
        """

        let decoded = try JSONDecoder().decode(Ledger.self, from: Data(v2JSON.utf8))
        try decoded.validate()

        #expect(decoded.accountGroupOrder == AccountKind.defaultGroupOrder)
        let account = try #require(decoded.accounts.first)
        #expect(account.includeInTotals == true)
        #expect(account.countTransfersAsExpense == false)
        #expect(account.transferExpenseCategory == nil)
        #expect(account.creditCardConfig == nil)
        #expect(account.loanConfig == nil)

        let food = try #require(decoded.categories.first(where: { $0.id == expenseCatID }))
        #expect(food.isDisabled == false)
        #expect(food.disabledSubcategories.isEmpty)
        #expect(food.enabledSubcategories == ["Lunch", "Dinner"])
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
