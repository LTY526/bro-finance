import Application
import Domain
import Foundation
import Testing

@Test func upcomingOccurrencesFiltersCurrentMonthAfterTodayAndRespectsLimits() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))

    func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    let bank = Account(name: "Bank", kind: .bank, currencyCode: "MYR")
    let today = try date(2026, 12, 20)

    // Due today -> should NOT appear in upcoming (it's in dueNow)
    let dueToday = RecurringSchedule(
        title: "Due Today",
        category: "Bills",
        accountID: bank.id,
        amount: 50_00,
        cadence: .monthly,
        anchorDay: 20,
        nextDueDate: try date(2026, 12, 20)
    )
    // Weekly starting Dec 22 -> Dec 22 and Dec 29 in Dec 2026
    let weekly = RecurringSchedule(
        title: "Weekly Gym",
        category: "Health",
        accountID: bank.id,
        amount: 30_00,
        cadence: .weekly,
        anchorDay: 22,
        nextDueDate: try date(2026, 12, 22)
    )
    // Installment with 1 remaining on Dec 28 -> shows 12/12 in Dec, nothing in Jan
    let finalInstallment = RecurringSchedule(
        scheduleType: .installment,
        title: "Phone Plan",
        category: "Bills",
        accountID: bank.id,
        amount: 200_00,
        cadence: .monthly,
        anchorDay: 28,
        nextDueDate: try date(2026, 12, 28),
        totalInstallments: 12,
        completedInstallments: 11
    )
    // Paused schedule -> excluded
    let paused = RecurringSchedule(
        title: "Paused Sub",
        category: "Bills",
        accountID: bank.id,
        amount: 10_00,
        cadence: .monthly,
        anchorDay: 25,
        nextDueDate: try date(2026, 12, 25),
        isActive: false
    )

    let ledger = Ledger(
        accounts: [bank],
        schedules: [dueToday, weekly, finalInstallment, paused],
        currencyCode: "MYR"
    )

    // Current month (Dec 2026)
    let decUpcoming = ledger.upcomingOccurrences(in: today, asOf: today, calendar: calendar)
    #expect(decUpcoming.map(\.schedule.title) == ["Weekly Gym", "Phone Plan", "Weekly Gym"])
    #expect(decUpcoming.map { calendar.component(.day, from: $0.dueDate) } == [22, 28, 29])
    #expect(decUpcoming[1].progressLabel == "12/12")

    // Past month (Nov 2026) -> empty
    let novUpcoming = ledger.upcomingOccurrences(in: try date(2026, 11, 15), asOf: today, calendar: calendar)
    #expect(novUpcoming.isEmpty)

    // Next month (Jan 2027) -> Phone Plan is done after Dec 28, Weekly Gym + Due Today roll into Jan
    let janUpcoming = ledger.upcomingOccurrences(in: try date(2027, 1, 15), asOf: today, calendar: calendar)
    #expect(!janUpcoming.contains { $0.schedule.title == "Phone Plan" })
    #expect(janUpcoming.contains { $0.schedule.title == "Due Today" })
    #expect(janUpcoming.filter { $0.schedule.title == "Weekly Gym" }.count == 4)
}

@Test func homeRepaymentsQueryMatchesRepaymentMonthWithoutCountingAsIncome() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))

    func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)))
    }

    let card = Account(name: "Card", kind: .creditCard, currencyCode: "MYR")
    let bank = Account(name: "CIMB", kind: .bank, currencyCode: "MYR")
    let sam = Share(name: "Sam", amount: 40_00)
    let novDate = try date(2026, 11, 28)
    let decRepayDate = try date(2026, 12, 15)

    let purchase = Purchase(
        title: "Dinner at Jalan Alor",
        category: "Food",
        accountID: card.id,
        total: 120_00,
        date: novDate,
        shares: [sam],
        repayments: [
            Repayment(shareID: sam.id, accountID: bank.id, amount: 40_00, date: decRepayDate)
        ]
    )

    let ledger = Ledger(accounts: [card, bank], purchases: [purchase], currencyCode: "MYR")

    // November has the purchase (net cost RM 80), NOT the December repayment.
    let novRepayments = ledger.repayments(in: novDate, calendar: calendar)
    #expect(novRepayments.isEmpty)

    // December has the repayment row for traceability, while income stays 0!
    let decSummary = ledger.summary(in: decRepayDate, calendar: calendar)
    #expect(decSummary.income == 0)
    #expect(decSummary.spent == 0)
    let decRepayments = ledger.repayments(in: decRepayDate, calendar: calendar)
    #expect(decRepayments.count == 1)
    #expect(decRepayments[0].purchaseTitle == "Dinner at Jalan Alor")
    #expect(decRepayments[0].friendName == "Sam")
    #expect(decRepayments[0].accountName == "CIMB")
    #expect(decRepayments[0].amount == 40_00)
    #expect(decRepayments[0].currencyCode == "MYR")
}
