import Domain
import Foundation

public struct MonthlyCashFlowPoint: Identifiable, Sendable, Equatable {
    public var id: Date { monthStart }
    public let monthStart: Date
    public let label: String
    public let spent: Int64
    public let income: Int64
    public var net: Int64 { income - spent }
}

public extension Ledger {
    func cashFlowTrend(endingIn month: Date, months: Int = 6, calendar: Calendar = .current) -> [MonthlyCashFlowPoint] {
        guard months > 0 else { return [] }
        let formatter = DateFormatter()
        formatter.locale = calendar.locale ?? .current
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM"

        return (0..<months).reversed().map { offset in
            let start = shiftedMonth(from: month, by: -offset, calendar: calendar)
            let totals = summary(in: start, calendar: calendar)
            return MonthlyCashFlowPoint(monthStart: start, label: formatter.string(from: start),
                                        spent: totals.spent, income: totals.income)
        }
    }
}
