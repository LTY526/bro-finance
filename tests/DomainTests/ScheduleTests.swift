import Domain
import Foundation
import Testing

struct ScheduleTests {
    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        return cal
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 10))!
    }

    @Test(arguments: [2024, 2025])
    func restoreMonthEndAnchor(year: Int) {
        let feb = RecurringSchedule.nextDate(after: date(year, 1, 31), cadence: .monthly, anchorDay: 31, calendar: calendar)
        #expect(feb == date(year, 2, year == 2024 ? 29 : 28))
        let march = RecurringSchedule.nextDate(after: feb, cadence: .monthly, anchorDay: 31, calendar: calendar)
        #expect(march == date(year, 3, 31))
    }

    @Test func quarterlyAndLeapDayYearly() {
        let april = RecurringSchedule.nextDate(after: date(2024, 1, 31), cadence: .quarterly, anchorDay: 31, calendar: calendar)
        #expect(april == date(2024, 4, 30))
        let july = RecurringSchedule.nextDate(after: april, cadence: .quarterly, anchorDay: 31, calendar: calendar)
        #expect(july == date(2024, 7, 31))
        var leap = date(2024, 2, 29)
        for year in 2025...2028 {
            leap = RecurringSchedule.nextDate(after: leap, cadence: .yearly, anchorDay: 29, calendar: calendar)
            #expect(leap == date(year, 2, year == 2028 ? 29 : 28))
        }
    }

    @Test func weeklyCadencesKeepLocalTimeAcrossDaylightSaving() {
        let before = date(2026, 3, 1)
        let week = RecurringSchedule.nextDate(after: before, cadence: .weekly, anchorDay: 1, calendar: calendar)
        let fortnight = RecurringSchedule.nextDate(after: before, cadence: .biweekly, anchorDay: 1, calendar: calendar)
        #expect(week == date(2026, 3, 8))
        #expect(fortnight == date(2026, 3, 15))
    }

    @Test func defaultsCalendarKeyAndCoding() throws {
        let bank = Account(name: "Bank", kind: .bank)
        let schedule = RecurringSchedule(title: "Rent", category: "Home/Rent", accountID: bank.id,
                                         amount: 90_000, anchorDay: 1, nextDueDate: date(2026, 3, 1))
        #expect(schedule.scheduleType == .recurring)
        #expect(!schedule.autoPost && schedule.isActive)
        #expect(schedule.progressLabel == nil)
        #expect(schedule.remainingInstallments == nil)
        #expect(schedule.reminderLeadDays == nil)
        let evening = date(2026, 3, 1).addingTimeInterval(12 * 3600)
        #expect(schedule.occurrenceKey(for: evening, calendar: calendar) == "2026-03-01")
        var utc = calendar
        utc.timeZone = .gmt
        #expect(schedule.occurrenceKey(for: evening, calendar: utc) == "2026-03-02")
        let ledger = Ledger(accounts: [bank], schedules: [schedule])
        let data = try JSONEncoder().encode(ledger)
        #expect(try JSONDecoder().decode(Ledger.self, from: data) == ledger)
    }
}
