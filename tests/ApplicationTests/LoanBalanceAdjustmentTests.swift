import Application
import Domain
import Foundation
import Testing

private final class InMemoryLedgerStore: PurchaseStore {
    var ledger: Ledger
    init(_ ledger: Ledger = Ledger()) { self.ledger = ledger }
    func load() throws -> Ledger { ledger }
    func save(_ ledger: Ledger) throws { self.ledger = ledger }
}

@Suite("V6-T01 — Dated loan balance adjustments, timestamps & clear semantics")
struct LoanBalanceAdjustmentTests {
    private static func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private static func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utcCalendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test("Non-accrual loan sync creates dated BalanceAdjustment without mutating openingBalance or prior history")
    func nonAccrualLoanSyncPreservesPriorHistory() throws {
        let cal = Self.utcCalendar()
        let jan1 = Self.utcDate(2026, 1, 1)
        let feb15 = Self.utcDate(2026, 2, 15)
        let mar15 = Self.utcDate(2026, 3, 15)
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 10_000_000, currencyCode: "MYR", openedAt: jan1)
        let loan = Account(
            name: "Car Loan",
            kind: .loan,
            openingBalance: -5_000_000,
            currencyCode: "MYR",
            loanConfig: LoanConfig(
                interestMethod: .flatRate,
                originalPrincipal: 5_000_000,
                tenureMonths: 60,
                annualInterestRate: 3.0,
                startDate: jan1
            ),
            openedAt: jan1
        )
        let febPayment = Purchase(
            kind: .transfer,
            title: "Loan Payment",
            category: "Transfer",
            accountID: bank.id,
            destinationAccountID: loan.id,
            total: 100_000,
            date: feb15
        )
        let session = try LedgerSession(store: InMemoryLedgerStore(
            Ledger(accounts: [bank, loan], purchases: [febPayment], currencyCode: "MYR")
        ))

        let janBefore = session.ledger.balance(for: loan.id, asOf: Self.utcDate(2026, 1, 31), calendar: cal)
        let febBefore = session.ledger.balance(for: loan.id, asOf: Self.utcDate(2026, 2, 28), calendar: cal)
        #expect(janBefore == -5_000_000)
        #expect(febBefore == -4_900_000)

        // Sync in March to RM 48,500.00 remaining (delta = +RM 500.00).
        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 4_850_000, asOf: mar15, now: mar15)

        // Opening balance is untouched and a dated .loanSync adjustment was appended.
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.openingBalance == -5_000_000)
        #expect(session.ledger.balanceAdjustments.count == 1)
        #expect(session.ledger.balanceAdjustments[0].deltaCents == 50_000)
        #expect(session.ledger.balanceAdjustments[0].reason == .loanSync)
        #expect(session.ledger.balanceAdjustments[0].date == mar15)

        // Prior history points are 100% immutable.
        #expect(session.ledger.balance(for: loan.id, asOf: Self.utcDate(2026, 1, 31), calendar: cal) == janBefore)
        #expect(session.ledger.balance(for: loan.id, asOf: Self.utcDate(2026, 2, 28), calendar: cal) == febBefore)
        #expect(session.ledger.balance(for: loan.id, asOf: mar15, calendar: cal) == -4_850_000)
        #expect(session.ledger.cashFlowBalance(for: loan.id) == -4_850_000)

        // Balance history reflects Jan/Feb untouched and March adjusted, with zero spending/income pollution.
        let history = session.ledger.balanceHistory(accountID: loan.id, granularity: .month, asOf: Self.utcDate(2026, 3, 31), calendar: cal)
        let pointsByMonth = Dictionary(uniqueKeysWithValues: history.points.map { (cal.component(.month, from: $0.interval.start), $0) })
        #expect(pointsByMonth[1]?.primaryValue == -5_000_000)
        #expect(pointsByMonth[2]?.primaryValue == -4_900_000)
        #expect(pointsByMonth[3]?.primaryValue == -4_850_000)

        let marSummary = session.ledger.summary(in: mar15, calendar: cal)
        #expect(marSummary.spent == 0)
        #expect(marSummary.income == 0)
        #expect(session.ledger.categoryBreakdown(in: mar15, calendar: cal).isEmpty)
    }

    @Test("Backdated sync earlier than latest adjustment or lastSyncedAt is rejected")
    func backdatedSyncEarlierThanPreviousSyncIsRejected() throws {
        let jan1 = Self.utcDate(2026, 1, 1)
        let mar15 = Self.utcDate(2026, 3, 15)
        let feb10 = Self.utcDate(2026, 2, 10)
        let loan = Account(name: "Loan", kind: .loan, openingBalance: -5_000_000, currencyCode: "MYR", openedAt: jan1)
        let session = try LedgerSession(store: InMemoryLedgerStore(Ledger(accounts: [loan], currencyCode: "MYR")))

        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 4_800_000, asOf: mar15)
        #expect(throws: LedgerError.self) {
            try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 4_900_000, asOf: feb10)
        }
    }

    @Test("Changing a loan account with balance adjustments to a non-loan kind is rejected")
    func cannotChangeAccountKindWhenLoanAdjustmentsExist() throws {
        let loan = Account(name: "Loan", kind: .loan, openingBalance: -1_000_000, currencyCode: "MYR")
        let session = try LedgerSession(store: InMemoryLedgerStore(Ledger(accounts: [loan], currencyCode: "MYR")))
        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 900_000, asOf: Self.utcDate(2026, 4, 1))

        var mutated = try #require(session.ledger.accounts.first(where: { $0.id == loan.id }))
        mutated.kind = .bank
        #expect(throws: LedgerError.self) {
            try session.saveAccount(mutated)
        }
    }

    @Test("clearTransactions folds loan adjustments into openingBalance and retires adjustment IDs")
    func clearTransactionsFoldsLoanAdjustmentsIntoOpeningBalance() throws {
        let loan = Account(name: "Mortgage", kind: .loan, openingBalance: -10_000_000, currencyCode: "MYR")
        let session = try LedgerSession(store: InMemoryLedgerStore(Ledger(accounts: [loan], currencyCode: "MYR")))
        try session.syncLoanBalance(accountID: loan.id, targetRemainingPrincipal: 9_600_000, asOf: Self.utcDate(2026, 5, 1))
        #expect(session.ledger.balanceAdjustments.count == 1)

        try session.clearTransactions()

        #expect(session.ledger.balanceAdjustments.isEmpty)
        #expect(session.ledger.accounts.first(where: { $0.id == loan.id })?.openingBalance == -9_600_000)
        #expect(session.ledger.cashFlowBalance(for: loan.id) == -9_600_000)

        let encoded = try JSONEncoder().encode(session.ledger)
        let decoded = try JSONDecoder().decode(Ledger.self, from: encoded)
        #expect(decoded == session.ledger)
    }

    @Test("Purchase createdAt and updatedAt stamp on create/edit/repayment and round-trip via Codable")
    func purchaseTimestampsStampAndRoundTrip() throws {
        let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000, currencyCode: "USD")
        let session = try LedgerSession(store: InMemoryLedgerStore(Ledger(accounts: [bank], currencyCode: "USD")))
        let t1 = Self.utcDate(2026, 6, 1, hour: 10)
        let t2 = Self.utcDate(2026, 6, 1, hour: 14)
        let t3 = Self.utcDate(2026, 6, 2, hour: 9)

        let friend = Share(name: "Alex", amount: 500)
        let bill = Purchase(title: "Lunch", category: "Food", accountID: bank.id, total: 1_000, date: t1, shares: [friend])
        try session.savePurchase(bill, now: t1)
        #expect(session.ledger.purchases[0].createdAt == t1)
        #expect(session.ledger.purchases[0].updatedAt == t1)

        var edited = session.ledger.purchases[0]
        edited.title = "Team Lunch"
        try session.savePurchase(edited, now: t2)
        #expect(session.ledger.purchases[0].createdAt == t1)
        #expect(session.ledger.purchases[0].updatedAt == t2)

        let repayment = Repayment(shareID: friend.id, accountID: bank.id, amount: 500, date: t3)
        try session.record(repayment, for: bill.id, settleShare: true, now: t3)
        #expect(session.ledger.purchases[0].createdAt == t1)
        #expect(session.ledger.purchases[0].updatedAt == t3)

        let data = try JSONEncoder().encode(session.ledger)
        let decoded = try JSONDecoder().decode(Ledger.self, from: data)
        #expect(decoded.purchases[0].createdAt == t1)
        #expect(decoded.purchases[0].updatedAt == t3)
        #expect(decoded == session.ledger)
    }
}
