import Domain
import Foundation

public struct DueItem: Identifiable, Sendable, Equatable {
    public enum Status: Sendable, Equatable {
        case overdue, dueToday, upcoming(daysUntil: Int)
    }

    public var id: UUID { schedule.id }
    public let schedule: RecurringSchedule
    public var dueDate: Date { schedule.nextDueDate }
    public let status: Status
}

public struct DueQueue: Sendable, Equatable {
    public fileprivate(set) var overdue: [DueItem] = []
    public fileprivate(set) var dueToday: [DueItem] = []
    public fileprivate(set) var upcoming: [DueItem] = []
    public var dueNow: [DueItem] { overdue + dueToday }
}

public struct UpcomingOccurrence: Identifiable, Sendable, Equatable {
    public let schedule: RecurringSchedule
    public let dueDate: Date
    public let installmentNumber: Int?

    public var id: String {
        "\(schedule.id.uuidString)-\(Int(dueDate.timeIntervalSince1970))"
    }

    public var progressLabel: String? {
        guard let total = schedule.totalInstallments, let installmentNumber else { return nil }
        return "\(min(installmentNumber, total))/\(total)"
    }
}

public extension Ledger {
    func dueQueue(
        asOf date: Date = .now, upcomingWindowDays: Int = 7, calendar: Calendar = .current
    ) -> DueQueue {
        let today = calendar.startOfDay(for: date)
        var queue = DueQueue()
        for schedule in schedules.sorted(by: { $0.nextDueDate < $1.nextDueDate })
        where schedule.isActive && !schedule.isFinished(calendar: calendar) {
            let due = calendar.startOfDay(for: schedule.nextDueDate)
            guard let days = calendar.dateComponents([.day], from: today, to: due).day else { continue }
            if days < 0 {
                queue.overdue.append(DueItem(schedule: schedule, status: .overdue))
            } else if days == 0 {
                queue.dueToday.append(DueItem(schedule: schedule, status: .dueToday))
            } else if days <= upcomingWindowDays {
                queue.upcoming.append(DueItem(schedule: schedule, status: .upcoming(daysUntil: days)))
            }
        }
        return queue
    }

    /// Projected upcoming occurrences for active schedules that fall strictly after `today`
    /// and within the financial month containing `month`.
    func upcomingOccurrences(
        in month: Date,
        asOf today: Date = .now,
        calendar: Calendar = .current
    ) -> [UpcomingOccurrence] {
        let interval = monthInterval(containing: month, calendar: calendar)
        let startOfToday = calendar.startOfDay(for: today)
        let intervalStartDay = calendar.startOfDay(for: interval.start)
        let intervalEndDay = calendar.startOfDay(for: interval.end)
        guard intervalEndDay > startOfToday else { return [] }
        var results: [UpcomingOccurrence] = []

        for schedule in schedules where schedule.isActive && !schedule.isFinished(calendar: calendar) {
            var cursor = schedule.nextDueDate
            var step = 0
            while step < 520 {
                let cursorDay = calendar.startOfDay(for: cursor)
                if cursorDay >= intervalEndDay { break }
                if let end = schedule.endDate, cursorDay > calendar.startOfDay(for: end) { break }
                if let remaining = schedule.remainingInstallments, step >= remaining { break }

                if cursorDay > startOfToday && cursorDay >= intervalStartDay {
                    let number = schedule.totalInstallments != nil ? schedule.completedInstallments + step + 1 : nil
                    results.append(UpcomingOccurrence(
                        schedule: schedule,
                        dueDate: cursor,
                        installmentNumber: number
                    ))
                }

                let next = RecurringSchedule.nextDate(
                    after: cursor,
                    cadence: schedule.cadence,
                    anchorDay: schedule.anchorDay,
                    calendar: calendar
                )
                if next <= cursor { break }
                cursor = next
                step += 1
            }
        }

        return results.sorted { lhs, rhs in
            let lDay = calendar.startOfDay(for: lhs.dueDate)
            let rDay = calendar.startOfDay(for: rhs.dueDate)
            if lDay != rDay { return lDay < rDay }
            let titleOrder = lhs.schedule.title.localizedStandardCompare(rhs.schedule.title)
            if titleOrder != .orderedSame {
                return titleOrder == .orderedAscending
            }
            return lhs.schedule.id.uuidString < rhs.schedule.id.uuidString
        }
    }

    /// Average monthly cost in the reporting currency, rounded once across all active expenses.
    func monthlyCommittedSpend(calendar: Calendar = .current) -> Int64 {
        var annual: Int128 = 0
        for schedule in schedules where schedule.isActive && schedule.kind == .expense && !schedule.isFinished(calendar: calendar) {
            let payments: Int128 = switch schedule.cadence {
            case .weekly: 52
            case .biweekly: 26
            case .monthly: 12
            case .quarterly: 4
            case .yearly: 1
            }
            annual += payments * Int128(convert(schedule.amount, from: currency(for: schedule.accountID), to: currencyCode))
        }
        return Int64(clamping: (annual + 6) / 12)
    }
}
