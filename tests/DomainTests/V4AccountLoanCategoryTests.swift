import Domain
import Foundation
import Testing

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
    let calendar = utcCalendar()
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}

@Suite("v4 Domain — Accounts, Loans, Credit Cards, Transfer-as-Expense & Categories")
struct V4AccountLoanCategoryTests {
    @Test("Simple loan mode and paid-off / degenerate loan edge cases")
    func simpleLoanAndDegenerateInputs() throws {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 6, 1)

        let simpleConfig = LoanConfig(
            interestMethod: .simple,
            originalPrincipal: 500_000,
            tenureMonths: 24,
            annualInterestRate: 0,
            monthlyPaymentOverride: 25_000,
            paidInstallments: 4
        )
        let summary = LoanCalculator.calculate(
            config: simpleConfig,
            currentBalanceCents: -300_000,
            asOf: asOf,
            calendar: calendar
        )
        #expect(summary.method == .simple)
        #expect(summary.remainingPrincipal == 300_000)
        #expect(summary.scheduledMonthlyPayment == 25_000)
        #expect(summary.calculatedMonthlyPayment == 0)
        #expect(summary.totalInterest == 0)
        #expect(summary.estimatedPayoffDate == nil)
        #expect(abs(summary.progressFraction - 0.4) < 0.0001)

        // Paid-off loan (balance >= 0)
        let paidOff = LoanCalculator.calculate(
            config: simpleConfig,
            currentBalanceCents: 0,
            asOf: asOf,
            calendar: calendar
        )
        #expect(paidOff.remainingPrincipal == 0)
        #expect(paidOff.progressFraction == 1.0)

        let overpaid = LoanCalculator.calculate(
            config: LoanConfig(interestMethod: .reducingBalance, originalPrincipal: 500_000, tenureMonths: 60, annualInterestRate: 4.0),
            currentBalanceCents: 1_000,
            asOf: asOf,
            calendar: calendar
        )
        #expect(overpaid.remainingPrincipal == 0)
        #expect(overpaid.nextPaymentInterest == 0)
        #expect(overpaid.nextPaymentPrincipal == 0)
        #expect(overpaid.estimatedRemainingMonths == 0)
        #expect(overpaid.estimatedPayoffDate == nil)
        #expect(overpaid.progressFraction == 1.0)

        // Zero/negative principal & tenureMonths do not crash or overflow
        #expect(LoanCalculator.reducingBalanceMonthlyPayment(principal: 0, annualRatePercent: 4.0, tenureMonths: 60) == 0)
        #expect(LoanCalculator.reducingBalanceMonthlyPayment(principal: -100, annualRatePercent: 4.0, tenureMonths: 60) == 0)
        #expect(LoanCalculator.reducingBalanceMonthlyPayment(principal: 100_000, annualRatePercent: 4.0, tenureMonths: 0) == 0)
        let degenerate = LoanCalculator.calculate(
            config: LoanConfig(interestMethod: .flatRate, originalPrincipal: 0, tenureMonths: 0, annualInterestRate: 3.0, paidInstallments: -5),
            currentBalanceCents: 0,
            asOf: asOf,
            calendar: calendar
        )
        #expect(degenerate.paidInstallments == 0)
        #expect(degenerate.progressFraction == 1.0)
    }

    @Test("Reducing balance 600-month loan converges with payoff date; negative amortization returns nil")
    func reducingBalance600MonthsAndNegativeAmortization() throws {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 6, 1)

        // Valid 600-month loan where PMT rounds down slightly (leaving 39 cents after month 600) must still yield payoff date
        let loan600 = LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: 10_000_000,
            tenureMonths: 600,
            annualInterestRate: 3.5
        )
        try loan600.validate()
        let summary600 = LoanCalculator.calculate(
            config: loan600,
            currentBalanceCents: -10_000_000,
            asOf: asOf,
            calendar: calendar
        )
        #expect((600...601).contains(summary600.estimatedRemainingMonths))
        #expect(summary600.estimatedPayoffDate != nil)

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
    }

    @Test("Flat rate Rule of 78 car loan: total repayable, monotonic progress, 600-month payoff date & past-tenure 0 interest")
    func flatRateRuleOf78Loan() throws {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 3, 1)

        let config = LoanConfig(
            interestMethod: .flatRate,
            originalPrincipal: 3_000_000, // RM 30,000
            tenureMonths: 60, // 5 years
            annualInterestRate: 3.10, // 3.10% flat -> RM 4,650 total interest
            paidInstallments: 0
        )
        let summary = LoanCalculator.calculate(
            config: config,
            currentBalanceCents: -3_465_000,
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
        #expect(summary.progressFraction == 0)

        // Monotonic progress across originalPrincipal boundary (no backward jump!)
        let abovePrincipal = LoanCalculator.calculate(config: config, currentBalanceCents: -3_003_000, asOf: asOf, calendar: calendar)
        let belowPrincipal = LoanCalculator.calculate(config: config, currentBalanceCents: -2_945_250, asOf: asOf, calendar: calendar)
        #expect(belowPrincipal.progressFraction > abovePrincipal.progressFraction)

        // Exact 600-month flat-rate loan still receives estimatedPayoffDate
        let flat600 = LoanConfig(
            interestMethod: .flatRate,
            originalPrincipal: 6_000_000,
            tenureMonths: 600,
            annualInterestRate: 0
        )
        let flat600Summary = LoanCalculator.calculate(
            config: flat600,
            currentBalanceCents: -6_000_000,
            asOf: asOf,
            calendar: calendar
        )
        #expect(flat600Summary.estimatedRemainingMonths == 600)
        #expect(flat600Summary.estimatedPayoffDate != nil)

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

    @Test("Credit card held installments, over-limit/overpaid guards, paused/completed exclusion and due date lookbacks")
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
        let activeSchedule = RecurringSchedule(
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
        let pausedSchedule = RecurringSchedule(
            scheduleType: .installment,
            kind: .expense,
            title: "Paused Plan",
            category: "Other",
            accountID: card.id,
            amount: 20_000,
            cadence: .monthly,
            anchorDay: 3,
            nextDueDate: asOf,
            totalInstallments: 12,
            completedInstallments: 2,
            isActive: false
        )
        let completedSchedule = RecurringSchedule(
            scheduleType: .installment,
            kind: .expense,
            title: "Finished Plan",
            category: "Other",
            accountID: card.id,
            amount: 30_000,
            cadence: .monthly,
            anchorDay: 3,
            nextDueDate: asOf,
            totalInstallments: 12,
            completedInstallments: 12,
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
        let ledger = Ledger(
            accounts: [card, excludedCard],
            schedules: [activeSchedule, pausedSchedule, completedSchedule, excludedSchedule],
            currencyCode: "MYR"
        )
        try ledger.validate()

        // Only active, incomplete schedule counts: 7 * 14997 = 104,979 cents
        #expect(ledger.heldInstallmentAmount(for: card.id) == 104_979)
        #expect(ledger.totalHeldInstallmentsInBaseCurrency() == 104_979)

        let status = try #require(ledger.creditCardStatus(for: card.id, asOf: asOf, calendar: calendar))
        #expect(status.usedCents == 50_000)
        #expect(status.heldInstallmentsCents == 104_979)
        #expect(status.availableLimitCents == Int64(345_021))
        #expect(status.nextStatementDate == utcDate(2026, 3, 25, hour: 0))
        #expect(status.nextDueDate == utcDate(2026, 3, 11, hour: 0))

        // Over-limit card: negative availableLimitCents, fractions clamped so usedFraction + heldFraction <= 1
        let overLimit = CreditCardCalculator.status(
            account: card,
            balanceCents: -450_000,
            heldInstallmentsCents: 200_000,
            asOf: asOf,
            calendar: calendar
        )
        #expect(overLimit.availableLimitCents == Int64(-150_000))
        #expect(overLimit.usedFraction + overLimit.heldFraction <= 1.000001)

        // Overpaid card (positive balance): usedCents == 0
        let overpaid = CreditCardCalculator.status(
            account: card,
            balanceCents: 25_000,
            heldInstallmentsCents: 0,
            asOf: asOf,
            calendar: calendar
        )
        #expect(overpaid.usedCents == 0)
        #expect(overpaid.availableLimitCents == Int64(500_000))

        // dayOfMonth(31) clamps to Feb 28 in non-leap year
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

        // daysAfterStatement(60) with statementDay == 31 on 2026-03-01 (non-leap year): Dec 31 + 60 = Mar 1 (due today!)
        let sixtyDayCard = Account(
            name: "60-Day Card",
            kind: .creditCard,
            currencyCode: "MYR",
            creditCardConfig: CreditCardConfig(statementDay: 31, dueDateRule: .daysAfterStatement(60))
        )
        let mar1Status = CreditCardCalculator.status(
            account: sixtyDayCard,
            balanceCents: 0,
            heldInstallmentsCents: 0,
            asOf: utcDate(2026, 3, 1),
            calendar: calendar
        )
        #expect(mar1Status.nextDueDate == utcDate(2026, 3, 1, hour: 0))
    }

    @Test("Validation bounds for CreditCardConfig, LoanConfig, Account transferExpenseCategory and CategoryGroupDefinition")
    func validationBoundsAndSanitization() throws {
        let bank = Account(
            name: "Bank",
            kind: .bank,
            currencyCode: "MYR",
            countTransfersAsExpense: true,
            transferExpenseCategory: "Bills"
        )
        // Account.init strips transferExpenseCategory & countTransfersAsExpense on unsupported kinds
        #expect(bank.countTransfersAsExpense == false)
        #expect(bank.transferExpenseCategory == nil)

        // JSON decode also strips stray transferExpenseCategory on unsupported kinds
        let bankWithStrayJSON = """
        {
          "id": "\(UUID().uuidString)",
          "name": "Stray Bank",
          "kind": "bank",
          "openingBalance": 0,
          "currencyCode": "MYR",
          "countTransfersAsExpense": true,
          "transferExpenseCategory": "Bills/Car"
        }
        """
        let decodedBank = try JSONDecoder().decode(Account.self, from: Data(bankWithStrayJSON.utf8))
        #expect(decodedBank.countTransfersAsExpense == false)
        #expect(decodedBank.transferExpenseCategory == nil)

        // CreditCardConfig bounds
        #expect(throws: LedgerError.self) { try CreditCardConfig(creditLimit: 0).validate() }
        #expect(throws: LedgerError.self) { try CreditCardConfig(creditLimit: -100).validate() }
        #expect(throws: LedgerError.self) { try CreditCardConfig(statementDay: 0).validate() }
        #expect(throws: LedgerError.self) { try CreditCardConfig(statementDay: 32).validate() }
        #expect(throws: LedgerError.self) { try CreditCardConfig(statementDay: 15, dueDateRule: .daysAfterStatement(0)).validate() }
        #expect(throws: LedgerError.self) { try CreditCardConfig(statementDay: 15, dueDateRule: .daysAfterStatement(61)).validate() }
        #expect(throws: LedgerError.self) { try CreditCardConfig(statementDay: nil, dueDateRule: .daysAfterStatement(20)).validate() }

        // LoanConfig bounds
        let now = utcDate(2026, 3, 1)
        #expect(throws: LedgerError.self) {
            try LoanConfig(interestMethod: .reducingBalance, originalPrincipal: 100_000, tenureMonths: 12, annualInterestRate: .nan).validate()
        }
        #expect(throws: LedgerError.self) {
            try LoanConfig(interestMethod: .reducingBalance, originalPrincipal: 100_000, tenureMonths: 12, annualInterestRate: -1.0).validate()
        }
        #expect(throws: LedgerError.self) {
            try LoanConfig(interestMethod: .reducingBalance, originalPrincipal: 100_000, tenureMonths: 12, annualInterestRate: 101.0).validate()
        }
        #expect(throws: LedgerError.self) {
            try LoanConfig(interestMethod: .reducingBalance, originalPrincipal: 100_000, tenureMonths: 12, annualInterestRate: 4.0, paidInstallments: 13).validate()
        }
        let dupID = UUID()
        #expect(throws: LedgerError.self) {
            try LoanConfig(
                interestMethod: .reducingBalance,
                originalPrincipal: 100_000,
                tenureMonths: 12,
                annualInterestRate: 5.0,
                rateHistory: [
                    LoanRateChange(id: dupID, effectiveDate: now, annualInterestRate: 5.0),
                    LoanRateChange(id: dupID, effectiveDate: now, annualInterestRate: 5.5)
                ]
            ).validate()
        }

        // Malformed transferExpenseCategory paths rejected by Ledger.validate()
        for badPath in ["Food / Lunch", "Food/Lunch/Extra", "Uncategorized/Sub", "Food/Uncategorized"] {
            let badLoan = Account(
                name: "Loan",
                kind: .loan,
                currencyCode: "MYR",
                countTransfersAsExpense: true,
                transferExpenseCategory: badPath
            )
            #expect(throws: LedgerError.self) {
                try Ledger(accounts: [bank, badLoan], currencyCode: "MYR").validate()
            }
        }

        // Invalid disabledSubcategories (unknown or duplicate case-insensitively) fail Ledger.validate()
        let food = CategoryGroupDefinition(kind: .expense, name: "Food", icon: "fork.knife", subcategories: ["Lunch"])
        let salary = CategoryGroupDefinition(kind: .income, name: "Salary", icon: "banknote.fill")
        let invalidUnknownSub = CategoryGroupDefinition(
            kind: .expense, name: "Bad1", icon: "tag", subcategories: ["A"], disabledSubcategories: ["Missing"]
        )
        #expect(throws: LedgerError.self) {
            try Ledger(accounts: [bank], currencyCode: "MYR", categories: [food, invalidUnknownSub, salary]).validate()
        }
        let invalidDupSub = CategoryGroupDefinition(
            kind: .expense, name: "Bad2", icon: "tag", subcategories: ["Coffee"], disabledSubcategories: ["Coffee", "coffee"]
        )
        #expect(throws: LedgerError.self) {
            try Ledger(accounts: [bank], currencyCode: "MYR", categories: [food, invalidDupSub, salary]).validate()
        }
    }

    @Test("TransferAccountingEffect returns neutral between two transfer-as-expense accounts and supports savings/investment")
    func transferAccountingEffectMatrix() throws {
        let bank = Account(name: "Bank", kind: .bank, currencyCode: "MYR")
        let savings = Account(name: "EPF", kind: .savings, currencyCode: "MYR", countTransfersAsExpense: true, transferExpenseCategory: "Savings")
        let investment = Account(name: "Moomoo", kind: .investment, currencyCode: "MYR", countTransfersAsExpense: true, transferExpenseCategory: "Investments")
        let ledger = Ledger(accounts: [bank, savings, investment], currencyCode: "MYR")

        let toSavings = Purchase(kind: .transfer, title: "Save", category: "Transfer", accountID: bank.id, destinationAccountID: savings.id, total: 10_000, date: .now)
        let fromInvestment = Purchase(kind: .transfer, title: "Withdraw", category: "Transfer", accountID: investment.id, destinationAccountID: bank.id, total: 5_000, date: .now)
        let betweenTwo = Purchase(kind: .transfer, title: "Rebalance", category: "Transfer", accountID: savings.id, destinationAccountID: investment.id, total: 3_000, date: .now)

        #expect(ledger.transferAccountingEffect(for: toSavings) == .expense(category: "Savings", baseAmount: 10_000))
        #expect(ledger.transferAccountingEffect(for: fromInvestment) == .income(baseAmount: 5_000))
        #expect(ledger.transferAccountingEffect(for: betweenTwo) == .neutral)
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

private func isoDay(_ date: Date) -> String {
    let parts = utcCalendar().dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

@Suite("v4.1 Domain — Loan auto-interest accrual (daily rest ÷ 365, monthly rest ÷ 12)")
struct V4LoanAutoInterestTests {
    /// Anonymized daily-rest fixture: RM 143,375.00 @ 4.25% p.a., start 2026-05-04, billing day 3.
    private func dailyRestConfig(lastSyncedAt: Date? = nil) -> LoanConfig {
        LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: 14_337_500,
            tenureMonths: 420,
            annualInterestRate: 4.25,
            startDate: utcDate(2026, 5, 4),
            lastSyncedAt: lastSyncedAt,
            interestAccrual: .dailyRest,
            interestBillingDay: 3
        )
    }

    /// Instalment of RM 657.00 on the billing day (same-day payment), an extra RM 657.00 on Oct 2 (double payment
    /// across Oct 2 & Oct 3), RM 658.00 in August and a RM 1,475.00 part-prepayment on Jul 4.
    private var dailyRestPayments: [(date: Date, deltaCents: Int64)] {
        var flows: [(date: Date, deltaCents: Int64)] = []
        for month in [6, 7, 9, 10, 11, 12] {
            flows.append((utcDate(2026, month, 3), 65_700))
        }
        flows.append((utcDate(2026, 8, 3), 65_800))
        flows.append((utcDate(2026, 10, 2), 65_700))
        flows.append((utcDate(2026, 7, 4), 147_500))
        return flows
    }

    @Test("Daily rest replays multi-payment cycles exactly (same-day payments, double payment Oct 2 & Oct 3) with 13-day unbilled accrual")
    func dailyRestMultiPaymentRegression() throws {
        let calendar = utcCalendar()
        let state = try #require(LoanCalculator.accrualState(
            config: dailyRestConfig(),
            openingBalanceCents: -14_337_500,
            cashFlows: dailyRestPayments,
            asOf: utcDate(2026, 12, 17),
            calendar: calendar
        ))

        let charges = state.capitalizedEvents.map { (isoDay($0.date), $0.capitalizedInterestCents) }
        #expect(charges.map(\.0) == ["2026-06-03", "2026-07-03", "2026-08-03", "2026-09-03", "2026-10-03", "2026-11-03", "2026-12-03"])
        #expect(charges.map(\.1) == [51_745, 50_027, 51_105, 51_052, 49_339, 50_703, 49_015])
        // RM 511.05, RM 510.52, RM 507.03 and RM 490.15 cycle charges
        #expect(Set(charges.map(\.1)).isSuperset(of: [51_105, 51_052, 50_703, 49_015]))

        #expect(state.accrual == .dailyRest)
        #expect(state.billingDay == 3)
        #expect(state.unbilledDays == 13)
        #expect(state.unbilledInterestCents == 21_218) // RM 212.18 over Dec 4 … Dec 16
        #expect(state.totalCapitalizedInterestCents == 352_986)
        #expect(state.billedPrincipalCents == 14_017_286)
        #expect(state.totalOutstandingCents == 14_038_504)
        #expect(isoDay(try #require(state.nextBillingDate)) == "2027-01-03")

        // Summary: remaining principal equals total outstanding; next instalment interest uses the exact 31-day cycle.
        let summary = LoanCalculator.calculate(
            config: dailyRestConfig(),
            currentBalanceCents: -state.totalOutstandingCents,
            accrualState: state,
            asOf: utcDate(2026, 12, 17),
            calendar: calendar
        )
        #expect(summary.remainingPrincipal == 14_038_504)
        #expect(summary.accrualState == state)
        // 31-day Dec 3 → Jan 3 cycle on RM 140,172.86 billed principal ≈ RM 505.97
        #expect(summary.nextPaymentInterest == 50_597)
    }

    @Test("Same-day payment reduces the balance before that day's interest; billing day charge includes the day itself")
    func sameDayPaymentAppliesBeforeInterest() throws {
        let calendar = utcCalendar()
        let config = LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: 10_000_000,
            tenureMonths: 120,
            annualInterestRate: 3.65,
            startDate: utcDate(2026, 1, 1),
            interestAccrual: .dailyRest,
            interestBillingDay: 10
        )
        // 3.65% / 365 = 0.01% per day: RM 100,000 → RM 10.00 a day.
        let noPayment = try #require(LoanCalculator.accrualState(
            config: config, openingBalanceCents: -10_000_000, cashFlows: [],
            asOf: utcDate(2026, 1, 11), calendar: calendar
        ))
        // Jan 1 … Jan 10 inclusive = 10 days of RM 10.00
        #expect(noPayment.capitalizedEvents.map(\.capitalizedInterestCents) == [10_000])
        #expect(noPayment.billedPrincipalCents == 10_010_000)

        let halfPayment: [(date: Date, deltaCents: Int64)] = [(utcDate(2026, 1, 10), 5_000_000)]
        let withPayment = try #require(LoanCalculator.accrualState(
            config: config, openingBalanceCents: -10_000_000,
            cashFlows: halfPayment,
            asOf: utcDate(2026, 1, 11), calendar: calendar
        ))
        // Jan 1 … Jan 9 at RM 10.00 (9 days) + Jan 10 on the reduced RM 50,000 balance (RM 5.00)
        #expect(withPayment.capitalizedEvents.map(\.capitalizedInterestCents) == [9_500])
        #expect(withPayment.billedPrincipalCents == 5_009_500)

        // A fee on the loan (negative delta) increases what is owed.
        let fee: [(date: Date, deltaCents: Int64)] = [(utcDate(2026, 1, 1), -100_000)]
        let withFee = try #require(LoanCalculator.accrualState(
            config: config, openingBalanceCents: -10_000_000,
            cashFlows: fee,
            asOf: utcDate(2026, 1, 2), calendar: calendar
        ))
        #expect(withFee.billedPrincipalCents == 10_100_000)
        #expect(withFee.unbilledDays == 1)
        #expect(withFee.unbilledInterestCents == 1_010)
    }

    @Test("Monthly rest charges balance × rate ÷ 12 on the billing day and clamps day 31 to month end")
    func monthlyRestWithMonthEndBillingDay() throws {
        let calendar = utcCalendar()
        let config = LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: 10_000_000,
            tenureMonths: 360,
            annualInterestRate: 6.0,
            startDate: utcDate(2026, 1, 15),
            interestAccrual: .monthlyRest,
            interestBillingDay: 31
        )
        let state = try #require(LoanCalculator.accrualState(
            config: config, openingBalanceCents: -10_000_000, cashFlows: [],
            asOf: utcDate(2026, 5, 1), calendar: calendar
        ))
        #expect(state.capitalizedEvents.map { isoDay($0.date) } == ["2026-01-31", "2026-02-28", "2026-03-31", "2026-04-30"])
        #expect(state.capitalizedEvents.map(\.capitalizedInterestCents) == [50_000, 50_250, 50_501, 50_754])
        #expect(state.billedPrincipalCents == 10_201_505)
        #expect(state.unbilledInterestCents == 0)
        #expect(state.unbilledDays == 0)
        #expect(state.totalOutstandingCents == 10_201_505)
        #expect(isoDay(try #require(state.nextBillingDate)) == "2026-05-31")

        // Leap-year February clamps to the 29th.
        let leap = try #require(LoanCalculator.accrualState(
            config: LoanConfig(
                interestMethod: .reducingBalance, originalPrincipal: 10_000_000, tenureMonths: 360,
                annualInterestRate: 6.0, startDate: utcDate(2028, 1, 15),
                interestAccrual: .monthlyRest, interestBillingDay: 30
            ),
            openingBalanceCents: -10_000_000, cashFlows: [],
            asOf: utcDate(2028, 3, 1), calendar: calendar
        ))
        #expect(leap.capitalizedEvents.map { isoDay($0.date) } == ["2028-01-30", "2028-02-29"])
    }

    @Test("Mid-month rate change (rateHistory) applies from its effective day in daily-rest accrual")
    func rateChangeAffectsDailyRestOnEffectiveDay() throws {
        let calendar = utcCalendar()
        let config = LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: 10_000_000,
            tenureMonths: 360,
            annualInterestRate: 4.0,
            startDate: utcDate(2026, 3, 1),
            rateHistory: [LoanRateChange(effectiveDate: utcDate(2026, 3, 16, hour: 9), annualInterestRate: 5.0)],
            interestAccrual: .dailyRest,
            interestBillingDay: 31
        )
        let billed = try #require(LoanCalculator.accrualState(
            config: config, openingBalanceCents: -10_000_000, cashFlows: [],
            asOf: utcDate(2026, 4, 1), calendar: calendar
        ))
        // 15 days @ 4% (Mar 1…15) + 16 days @ 5% (Mar 16…31) on RM 100,000.00
        #expect(billed.capitalizedEvents.map(\.capitalizedInterestCents) == [38_356])
        #expect(billed.billedPrincipalCents == 10_038_356)

        let midCycle = try #require(LoanCalculator.accrualState(
            config: config, openingBalanceCents: -10_000_000, cashFlows: [],
            asOf: utcDate(2026, 3, 20), calendar: calendar
        ))
        // Mar 1…19: 15 days @ 4% + 4 days @ 5%
        #expect(midCycle.unbilledDays == 19)
        #expect(midCycle.unbilledInterestCents == 21_918)
    }

    @Test("accrualState is nil unless reducing balance, accrual on, billing day valid and as-of is not before the anchor")
    func accrualStateGuards() {
        let calendar = utcCalendar()
        let asOf = utcDate(2026, 6, 1)
        func state(_ config: LoanConfig, asOf: Date = asOf) -> LoanAccrualState? {
            LoanCalculator.accrualState(config: config, openingBalanceCents: -1_000_000, cashFlows: [], asOf: asOf, calendar: calendar)
        }
        let base = LoanConfig(
            interestMethod: .reducingBalance, originalPrincipal: 1_000_000, tenureMonths: 12,
            annualInterestRate: 4, startDate: utcDate(2026, 5, 1),
            interestAccrual: .dailyRest, interestBillingDay: 5
        )
        #expect(state(base) != nil)

        var off = base
        off.interestAccrual = .off
        #expect(state(off) == nil)

        var flat = base
        flat.interestMethod = .flatRate
        #expect(state(flat) == nil)

        var noDay = base
        noDay.interestBillingDay = nil
        #expect(state(noDay) == nil)

        var badDay = base
        badDay.interestBillingDay = 32
        #expect(state(badDay) == nil)

        var noAnchor = base
        noAnchor.startDate = nil
        #expect(state(noAnchor) == nil)
        noAnchor.lastSyncedAt = utcDate(2026, 5, 20)
        #expect(state(noAnchor) != nil)

        #expect(state(base, asOf: utcDate(2026, 4, 30)) == nil)

        // Accrual state keeps `calculate` consistent without accrual: nil state → monthly-average next interest.
        let plain = LoanCalculator.calculate(config: off, currentBalanceCents: -1_200_000, asOf: asOf, calendar: calendar)
        #expect(plain.accrualState == nil)
        #expect(plain.nextPaymentInterest == 4_000)
    }

    @Test("Overpaid loans preserve credit, never go negative, and stop accruing interest")
    func overpaidLoanAccruesNothing() throws {
        let baseConfig = LoanConfig(
            interestMethod: .reducingBalance, originalPrincipal: 1_000_000, tenureMonths: 12,
            annualInterestRate: 5, startDate: utcDate(2026, 1, 1),
            interestAccrual: .dailyRest, interestBillingDay: 15
        )
        // Same-day overpayment: zero owed from day 1, zero capitalized interest
        let sameDayFlow: [(date: Date, deltaCents: Int64)] = [(utcDate(2026, 1, 1), 1_200_000)]
        let sameDay = try #require(LoanCalculator.accrualState(
            config: baseConfig,
            openingBalanceCents: -1_000_000,
            cashFlows: sameDayFlow,
            asOf: utcDate(2026, 3, 1), calendar: utcCalendar()
        ))
        #expect(sameDay.billedPrincipalCents == 0)
        #expect(sameDay.totalOutstandingCents == 0)
        #expect(sameDay.capitalizedEvents.isEmpty)

        // Next-day overpayment: day 1 accrues 137c (absorbed by +200,000c credit), Feb has 0 interest, owed stays 0
        let nextDayFlow: [(date: Date, deltaCents: Int64)] = [(utcDate(2026, 1, 2), 1_200_000)]
        let nextDay = try #require(LoanCalculator.accrualState(
            config: baseConfig,
            openingBalanceCents: -1_000_000,
            cashFlows: nextDayFlow,
            asOf: utcDate(2026, 3, 1), calendar: utcCalendar()
        ))
        #expect(nextDay.billedPrincipalCents == 0)
        #expect(nextDay.totalOutstandingCents == 0)
        #expect(nextDay.capitalizedEvents.count == 1)
        #expect(nextDay.capitalizedEvents.first?.capitalizedInterestCents == 137)
    }

    @Test("v0.4.0 LoanConfig JSON without interestAccrual / interestBillingDay decodes with accrual off")
    func backwardCompatibleLoanConfigDecode() throws {
        let legacyJSON = """
        {
          "interestMethod": "reducingBalance",
          "originalPrincipal": 10000000,
          "tenureMonths": 360,
          "annualInterestRate": 4.2,
          "paidInstallments": 3,
          "rateHistory": []
        }
        """
        let decoded = try JSONDecoder().decode(LoanConfig.self, from: Data(legacyJSON.utf8))
        #expect(decoded.interestAccrual == .off)
        #expect(decoded.interestBillingDay == nil)
        #expect(decoded.paidInstallments == 3)
        try decoded.validate()

        var upgraded = decoded
        upgraded.interestAccrual = .monthlyRest
        upgraded.interestBillingDay = 31
        let roundTripped = try JSONDecoder().decode(LoanConfig.self, from: JSONEncoder().encode(upgraded))
        #expect(roundTripped == upgraded)
        #expect(roundTripped.interestAccrual == .monthlyRest)
        #expect(roundTripped.interestBillingDay == 31)

        #expect(LoanInterestAccrual.off.shortLabel == nil)
        #expect(LoanInterestAccrual.dailyRest.shortLabel == "Daily rest")
        #expect(LoanInterestAccrual.monthlyRest.shortLabel == "Monthly rest")
        #expect(LoanInterestAccrual.allCases.map(\.title) == ["Off (manual sync)", "Daily rest (÷ 365)", "Monthly rest (÷ 12)"])
    }

    @Test("Validation rejects accrual on simple / flat-rate loans, missing anchor dates, and missing or out-of-range billing days")
    func accrualValidation() throws {
        func config(
            _ method: LoanInterestMethod,
            _ accrual: LoanInterestAccrual,
            day: Int?,
            startDate: Date? = utcDate(2026, 1, 1)
        ) -> LoanConfig {
            LoanConfig(
                interestMethod: method, originalPrincipal: 1_000_000, tenureMonths: 12,
                annualInterestRate: 4, startDate: startDate,
                interestAccrual: accrual, interestBillingDay: day
            )
        }
        try config(.reducingBalance, .dailyRest, day: 31).validate()
        try config(.reducingBalance, .monthlyRest, day: 1).validate()
        try config(.reducingBalance, .off, day: nil, startDate: nil).validate()

        #expect(throws: LedgerError.self) { try config(.simple, .dailyRest, day: 5).validate() }
        #expect(throws: LedgerError.self) { try config(.flatRate, .monthlyRest, day: 5).validate() }
        #expect(throws: LedgerError.self) { try config(.reducingBalance, .dailyRest, day: nil).validate() }
        #expect(throws: LedgerError.self) { try config(.reducingBalance, .dailyRest, day: 0).validate() }
        #expect(throws: LedgerError.self) { try config(.reducingBalance, .monthlyRest, day: 32).validate() }
        #expect(throws: LedgerError.self) { try config(.reducingBalance, .off, day: 40).validate() }
        #expect(throws: LedgerError.self) { try config(.reducingBalance, .dailyRest, day: 3, startDate: nil).validate() }
    }
}
