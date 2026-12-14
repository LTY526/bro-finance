import Domain
import Foundation
import UserNotifications

enum ScheduleReminderService {
    private static let prefix = "schedule."
    private static var isolated: Bool {
        ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] != nil
    }

    static func requestAccess() async throws -> Bool {
        guard !isolated else { return true }
        return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func synchronize(ledger: Ledger, hideBalances: Bool, calendar: Calendar, now: Date = .now) async throws {
        guard !isolated else { return }
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        try Task.checkCancellation()
        let existing = pending.filter { $0.identifier.hasPrefix(prefix) }
        var obsolete = Set(existing.map(\.identifier))
        var updates: [UNNotificationRequest] = []
        for schedule in ledger.schedules where schedule.isActive && !schedule.isFinished(calendar: calendar) {
            guard let fire = reminderDate(for: schedule, calendar: calendar), fire > now else { continue }
            let id = prefix + schedule.id.uuidString
            let content = UNMutableNotificationContent()
            content.title = schedule.title
            content.body = body(for: schedule, currency: ledger.currency(for: schedule.accountID), hideBalances: hideBalances)
            content.sound = .default
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            if let old = existing.first(where: { $0.identifier == id }),
               old.content.title == content.title, old.content.body == content.body,
               (old.trigger as? UNCalendarNotificationTrigger)?.dateComponents == components {
                obsolete.remove(id)
            } else {
                updates.append(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
        try Task.checkCancellation()
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: Array(obsolete)) }
        if hideBalances {
            let delivered = await center.deliveredNotifications()
            center.removeDeliveredNotifications(withIdentifiers: delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) })
        }
        guard !updates.isEmpty else { return }
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }
        for request in updates {
            try Task.checkCancellation()
            try await center.add(request)
        }
    }

    static func reminderDate(for schedule: RecurringSchedule, calendar: Calendar) -> Date? {
        guard let lead = schedule.reminderLeadDays,
              let day = calendar.date(byAdding: .day, value: -lead, to: schedule.nextDueDate) else { return nil }
        return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day)
    }

    static func body(for schedule: RecurringSchedule, currency: String, hideBalances: Bool) -> String {
        let day = schedule.nextDueDate.formatted(.dateTime.month(.abbreviated).day())
        let amount = hideBalances ? "" : MoneyInput.display(schedule.amount, currency: currency) + " · "
        return amount + "Due \(day)"
    }
}
