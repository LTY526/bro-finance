import Domain
import Foundation

public extension LedgerSession {
    func saveSchedule(_ schedule: RecurringSchedule, calendar: Calendar = .current) throws {
        try commit { try $0.saveSchedule(schedule, calendar: calendar) }
    }

    func deleteSchedule(id: UUID) throws {
        try commit { try $0.deleteSchedule(id: id) }
    }

    @discardableResult
    func postDueOccurrence(
        scheduleID: UUID, occurrenceDate: Date, overrideAmount: Int64? = nil,
        overrideDestinationAmount: Int64? = nil, overrideDate: Date? = nil, calendar: Calendar = .current
    ) throws -> Purchase {
        try commit {
            try $0.postDueOccurrence(scheduleID: scheduleID, occurrenceDate: occurrenceDate,
                                     overrideAmount: overrideAmount, overrideDestinationAmount: overrideDestinationAmount,
                                     overrideDate: overrideDate, calendar: calendar)
        }
    }

    func skipDueOccurrence(scheduleID: UUID, occurrenceDate: Date, calendar: Calendar = .current) throws {
        try commit {
            try $0.skipDueOccurrence(scheduleID: scheduleID, occurrenceDate: occurrenceDate, calendar: calendar)
        }
    }

    @discardableResult
    func processAutoPostSchedules(asOf date: Date = .now, calendar: Calendar = .current) throws -> [Purchase] {
        try commit { try $0.processAutoPostSchedules(asOf: date, calendar: calendar) }
    }
}
