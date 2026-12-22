import Domain
import Foundation

public enum BudgetAlertLevel: String, Sendable, Equatable {
    case onTrack, warning70, nearLimit90, overBudget100
}

public struct BudgetProgress: Identifiable, Sendable, Equatable {
    public var id: UUID { budget.id }
    public let budget: Budget
    public let spent: Int64
    public let remainingDaysIncludingToday: Int
    public var remaining: Int64 { budget.limit - spent }
    public var fractionUsed: Double { Double(spent) / Double(budget.limit) }

    public var alertLevel: BudgetAlertLevel {
        switch fractionUsed {
        case 1...: .overBudget100
        case 0.9...: .nearLimit90
        case 0.7...: .warning70
        default: .onTrack
        }
    }

    public var dailyAllowance: Int64 {
        guard remaining > 0, remainingDaysIncludingToday > 0 else { return 0 }
        var amount = Decimal(remaining) / Decimal(remainingDaysIncludingToday)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }
}

public extension Ledger {
    func budgetProgress(in month: Date, asOf today: Date = .now, calendar: Calendar = .current) -> [BudgetProgress] {
        guard !budgets.isEmpty else { return [] }
        return monthlyInsights(in: month, asOf: today, calendar: calendar).budgets
    }

    /// Use the same financial month and expense breakdown for all three sections.
    func monthlyInsights(in month: Date, asOf today: Date = .now, calendar: Calendar = .current)
        -> (summary: MonthSummary, categories: [CategorySpend], budgets: [BudgetProgress]) {
        let summary = summary(in: month, calendar: calendar)
        let categories = categoryBreakdown(for: summary, calendar: calendar)
        let interval = monthInterval(containing: month, calendar: calendar)
        let start = max(interval.start, calendar.startOfDay(for: today))
        let days = max(0, calendar.dateComponents([.day], from: start, to: interval.end).day ?? 0)
        var totals = [String: Int128]()
        for category in categories {
            totals[category.parent.lowercased(), default: 0] += Int128(category.spent)
        }
        let progress = budgets.map { budget in
            let spent = budget.category.map { Int64(clamping: totals[$0.lowercased(), default: 0]) } ?? summary.spent
            return BudgetProgress(budget: budget, spent: spent, remainingDaysIncludingToday: days)
        }.sorted {
            if $0.budget.category == nil { return $1.budget.category != nil }
            if $1.budget.category == nil { return false }
            return $0.fractionUsed > $1.fractionUsed
        }
        return (summary, categories, progress)
    }
}
