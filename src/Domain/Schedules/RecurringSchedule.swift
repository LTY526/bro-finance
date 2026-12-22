import Foundation

public struct RecurringSchedule: Identifiable, Codable, Sendable, Equatable {
    public enum ScheduleType: String, CaseIterable, Codable, Sendable {
        case recurring, installment
    }

    public enum Cadence: String, CaseIterable, Codable, Sendable {
        case weekly, biweekly, monthly, quarterly, yearly
    }

    public let id: UUID
    public var scheduleType: ScheduleType
    public var kind: Purchase.Kind
    public var title: String
    public var category: String
    public var accountID: UUID
    public var destinationAccountID: UUID?
    public var amount: Int64
    public var destinationAmount: Int64?
    public var cadence: Cadence
    public var anchorDay: Int
    public var nextDueDate: Date
    public var endDate: Date?
    public var totalInstallments: Int?
    public internal(set) var completedInstallments: Int
    public var autoPost: Bool
    public var reminderLeadDays: Int?
    public var isActive: Bool
    public internal(set) var handledOccurrenceKeys: Set<String>
    public internal(set) var revision: UUID?

    public init(
        id: UUID = UUID(), scheduleType: ScheduleType = .recurring, kind: Purchase.Kind = .expense,
        title: String, category: String, accountID: UUID, destinationAccountID: UUID? = nil,
        amount: Int64, destinationAmount: Int64? = nil, cadence: Cadence = .monthly,
        anchorDay: Int, nextDueDate: Date, endDate: Date? = nil,
        totalInstallments: Int? = nil, completedInstallments: Int = 0, autoPost: Bool = false,
        reminderLeadDays: Int? = nil, isActive: Bool = true, handledOccurrenceKeys: Set<String> = []
    ) {
        self.id = id
        self.scheduleType = scheduleType
        self.kind = kind
        self.title = title
        self.category = category
        self.accountID = accountID
        self.destinationAccountID = destinationAccountID
        self.amount = amount
        self.destinationAmount = destinationAmount
        self.cadence = cadence
        self.anchorDay = anchorDay
        self.nextDueDate = nextDueDate
        self.endDate = endDate
        self.totalInstallments = totalInstallments
        self.completedInstallments = completedInstallments
        self.autoPost = autoPost
        self.reminderLeadDays = reminderLeadDays
        self.isActive = isActive
        self.handledOccurrenceKeys = handledOccurrenceKeys
    }

    public var remainingInstallments: Int? {
        guard scheduleType == .installment, let totalInstallments else { return nil }
        return totalInstallments - completedInstallments
    }

    public var progressLabel: String? {
        guard let remainingInstallments, let totalInstallments else { return nil }
        return "\(completedInstallments)/\(totalInstallments) · \(remainingInstallments) left"
    }

    public func isFinished(calendar: Calendar = .current) -> Bool {
        remainingInstallments == 0 ||
            endDate.map { calendar.compare(nextDueDate, to: $0, toGranularity: .day) == .orderedDescending } == true
    }

    public func occurrenceKey(for date: Date, calendar: Calendar = .current) -> String {
        String(format: "%04d-%02d-%02d", calendar.component(.year, from: date),
               calendar.component(.month, from: date), calendar.component(.day, from: date))
    }

    public static func nextDate(
        after date: Date, cadence: Cadence, anchorDay: Int, calendar: Calendar = .current
    ) -> Date {
        let months: Int
        switch cadence {
        case .weekly, .biweekly:
            return calendar.date(byAdding: .day, value: cadence == .weekly ? 7 : 14, to: date) ?? date
        case .monthly: months = 1
        case .quarterly: months = 3
        case .yearly: months = 12
        }
        // Always restore the original day, even if the previous month was shorter.
        guard let target = calendar.date(byAdding: .month, value: months, to: date),
              let days = calendar.range(of: .day, in: .month, for: target) else { return date }
        let offset = min(anchorDay, days.count) - calendar.component(.day, from: target)
        return calendar.date(byAdding: .day, value: offset, to: target) ?? date
    }

    func validate(accounts: Set<UUID>, currencies: [UUID: String], ids: inout Set<UUID>) throws {
        guard accounts.contains(accountID) else {
            throw LedgerError.invalid("Choose an active account before starting this schedule.")
        }
        guard ids.insert(id).inserted,
              !title.trimmed.isEmpty, !category.trimmed.isEmpty,
              (1...moneyLimit).contains(amount), (1...31).contains(anchorDay),
              nextDueDate.timeIntervalSinceReferenceDate.isFinite,
              endDate?.timeIntervalSinceReferenceDate.isFinite != false else {
            throw LedgerError.invalid("Check the schedule, account, amount and dates.")
        }
        if kind == .transfer {
            guard let destinationAccountID, accounts.contains(destinationAccountID), destinationAccountID != accountID else {
                throw LedgerError.invalid("Choose a different destination account.")
            }
            if currencies[accountID] != currencies[destinationAccountID] {
                guard let destinationAmount, (1...moneyLimit).contains(destinationAmount) else {
                    throw LedgerError.invalid("Enter a positive destination amount for this transfer.")
                }
            } else if destinationAmount != nil {
                throw LedgerError.invalid("Use one amount for a same-currency transfer.")
            }
        } else if destinationAccountID != nil || destinationAmount != nil {
            throw LedgerError.invalid("Only transfers can have a destination.")
        }
        if scheduleType == .installment {
            guard let totalInstallments, totalInstallments >= 2,
                  (0...totalInstallments).contains(completedInstallments) else {
                throw LedgerError.invalid("Choose at least two installments and check the number already paid.")
            }
        } else if totalInstallments != nil || completedInstallments != 0 {
            throw LedgerError.invalid("Only installment plans can track payments.")
        }
        if let reminderLeadDays, ![0, 1, 3, 7].contains(reminderLeadDays) {
            throw LedgerError.invalid("Choose a reminder on the due date or 1, 3 or 7 days before.")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(scheduleType, forKey: .scheduleType)
        try container.encode(kind, forKey: .kind)
        try container.encode(title, forKey: .title)
        try container.encode(category, forKey: .category)
        try container.encode(accountID, forKey: .accountID)
        try container.encodeIfPresent(destinationAccountID, forKey: .destinationAccountID)
        try container.encode(amount, forKey: .amount)
        try container.encodeIfPresent(destinationAmount, forKey: .destinationAmount)
        try container.encode(cadence, forKey: .cadence)
        try container.encode(anchorDay, forKey: .anchorDay)
        try container.encode(nextDueDate, forKey: .nextDueDate)
        try container.encodeIfPresent(endDate, forKey: .endDate)
        try container.encodeIfPresent(totalInstallments, forKey: .totalInstallments)
        try container.encode(completedInstallments, forKey: .completedInstallments)
        try container.encode(autoPost, forKey: .autoPost)
        try container.encodeIfPresent(reminderLeadDays, forKey: .reminderLeadDays)
        try container.encode(isActive, forKey: .isActive)
        try container.encode(handledOccurrenceKeys.sorted(), forKey: .handledOccurrenceKeys)
        try container.encodeIfPresent(revision, forKey: .revision)
    }

    mutating func advance(key: String, posted: Bool, calendar: Calendar) throws {
        let next = Self.nextDate(after: nextDueDate, cadence: cadence, anchorDay: anchorDay, calendar: calendar)
        guard next > nextDueDate else { throw LedgerError.invalid("Choose a valid next due date.") }
        handledOccurrenceKeys.insert(key)
        if posted && scheduleType == .installment { completedInstallments += 1 }
        nextDueDate = next
        if isFinished(calendar: calendar) { isActive = false }
        revision = UUID()
    }
}
