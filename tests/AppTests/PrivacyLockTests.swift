import Domain
import Foundation
import Testing
@testable import BroFinance

@MainActor @Test func privacyMasksVisibleAndSpokenAmountsWithoutLeakingAcrossLaunches() {
    let privacy = PrivacyLock()
    #expect(!privacy.hideBalances)
    #expect(!privacy.biometricLockEnabled)
    privacy.background()
    #expect(!privacy.isLocked)
    let value = "-$25.50"
    #expect(privacy.mask(value) == value)
    #expect(privacy.accessibilityAmount(value) == value)
    privacy.hideBalances = true
    #expect(privacy.mask(value) == "••••")
    #expect(privacy.accessibilityAmount(value) == "Hidden amount")
    #expect(!PrivacyLock().hideBalances)
}

@Test func scheduleReminderOmitsHiddenAmountsAndSkipsSystemAccessInTests() async throws {
    let account = Account(name: "Bank", kind: .bank)
    let plan = RecurringSchedule(title: "Phone", category: "Bills/Phone", accountID: account.id, amount: 12_345,
                                 anchorDay: 1, nextDueDate: .now, reminderLeadDays: 1)
    let hidden = ScheduleReminderService.body(for: plan, currency: "USD", hideBalances: true)
    let visible = ScheduleReminderService.body(for: plan, currency: "USD", hideBalances: false)
    let amount = MoneyInput.display(plan.amount, currency: "USD")
    #expect(!hidden.contains(amount))
    #expect(visible.contains(amount))
    if ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] != nil {
        #expect(try await ScheduleReminderService.requestAccess())
        try await ScheduleReminderService.synchronize(ledger: Ledger(accounts: [account], schedules: [plan]),
                                                     hideBalances: true, calendar: .current)
    }
}

@Test func scheduleRemindersUseLocalMorningAcrossMonthBoundaries() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Asia/Kuala_Lumpur"))
    let due = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 18)))
    var plan = RecurringSchedule(title: "Rent", category: "Home/Rent", accountID: UUID(), amount: 100_000,
                                 anchorDay: 1, nextDueDate: due)
    #expect(ScheduleReminderService.reminderDate(for: plan, calendar: calendar) == nil)
    for (lead, month, day) in [(0, 3, 1), (1, 2, 28), (3, 2, 26), (7, 2, 22)] {
        plan.reminderLeadDays = lead
        let expected = calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 9))
        #expect(ScheduleReminderService.reminderDate(for: plan, calendar: calendar) == expected)
    }
}
