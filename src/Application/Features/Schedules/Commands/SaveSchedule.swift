import Domain
import Foundation

public extension LedgerSession {
    func saveSchedule(_ schedule: RecurringSchedule, calendar: Calendar = .current) throws {
        try commit(audit: { _, after, _ in
            let currency = after.currency(for: schedule.accountID)
            return AuditEntry(
                action: .scheduleSaved,
                entityKind: "schedule",
                entityID: schedule.id,
                summary: "Saved schedule \(schedule.title) (\(AuditEntry.formatCents(schedule.amount, currency: currency)))",
                redactedSummary: "Saved schedule \(schedule.title)",
                changedFields: ["schedules"]
            )
        }) { try $0.saveSchedule(schedule, calendar: calendar) }
    }

    func deleteSchedule(id: UUID) throws {
        try commit(audit: { before, _, _ in
            let title = before.schedules.first(where: { $0.id == id })?.title ?? "Schedule"
            return AuditEntry(action: .scheduleDeleted, entityKind: "schedule", entityID: id, summary: "Deleted schedule \(title)", changedFields: ["schedules"])
        }) { try $0.deleteSchedule(id: id) }
    }

    @discardableResult
    func postDueOccurrence(
        scheduleID: UUID, occurrenceDate: Date, overrideAmount: Int64? = nil,
        overrideDestinationAmount: Int64? = nil, overrideDate: Date? = nil, calendar: Calendar = .current
    ) throws -> Purchase {
        try commit(audit: { _, after, purchase in
            let currency = after.currency(for: purchase.accountID)
            return AuditEntry(
                action: .schedulePosted,
                entityKind: "purchase",
                entityID: purchase.id,
                summary: "Posted scheduled \(purchase.title) (\(AuditEntry.formatCents(purchase.total, currency: currency)))",
                redactedSummary: "Posted scheduled \(purchase.title)",
                changedFields: ["purchases", "schedules"]
            )
        }) {
            try $0.postDueOccurrence(scheduleID: scheduleID, occurrenceDate: occurrenceDate,
                                     overrideAmount: overrideAmount, overrideDestinationAmount: overrideDestinationAmount,
                                     overrideDate: overrideDate, calendar: calendar)
        }
    }

    func skipDueOccurrence(scheduleID: UUID, occurrenceDate: Date, calendar: Calendar = .current) throws {
        try commit(audit: { _, after, _ in
            let title = after.schedules.first(where: { $0.id == scheduleID })?.title ?? "Schedule"
            return AuditEntry(action: .scheduleSaved, entityKind: "schedule", entityID: scheduleID, summary: "Skipped due occurrence for \(title)", changedFields: ["schedules"])
        }) {
            try $0.skipDueOccurrence(scheduleID: scheduleID, occurrenceDate: occurrenceDate, calendar: calendar)
        }
    }

    @discardableResult
    func processAutoPostSchedules(asOf date: Date = .now, calendar: Calendar = .current) throws -> [Purchase] {
        try commit(audit: { _, _, posted in
            guard !posted.isEmpty else { return nil }
            return AuditEntry(
                action: .schedulePosted,
                entityKind: "schedule",
                summary: "Auto-posted \(posted.count) scheduled transaction\(posted.count == 1 ? "" : "s")",
                changedFields: ["purchases", "schedules"]
            )
        }) { try $0.processAutoPostSchedules(asOf: date, calendar: calendar) }
    }
}
