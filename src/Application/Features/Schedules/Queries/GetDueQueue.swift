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
