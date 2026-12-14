import Domain
import Foundation

public struct MonthSummary: Sendable {
    public let purchases: [Purchase]
    public let paid: Int64
    public let spent: Int64
    public let income: Int64

    public var balance: Int64 {
        Int64(clamping: Int128(income) - Int128(spent))
    }

    public init(purchases: [Purchase], paid: Int64, spent: Int64, income: Int64 = 0) {
        self.purchases = purchases
        self.paid = paid
        self.spent = spent
        self.income = income
    }
}

public extension Ledger {
    func summary(in month: Date, calendar: Calendar) -> MonthSummary {
        guard let interval = calendar.dateInterval(of: .month, for: month) else {
            return MonthSummary(purchases: [], paid: 0, spent: 0, income: 0)
        }
        var paid: Int128 = 0
        var spent: Int128 = 0
        var income: Int128 = 0
        var entries = [Purchase]()
        for purchase in purchases.reversed() where purchase.date >= interval.start && purchase.date < interval.end {
            switch purchase.kind {
            case .expense:
                paid += Int128(purchase.total)
                spent += Int128(purchase.netCost)
                if purchase.repaymentSurplus > 0 {
                    income += Int128(purchase.repaymentSurplus)
                }
            case .income:
                income += Int128(purchase.total)
            case .transfer:
                break
            }
            entries.append(purchase)
        }
        entries.sort { $0.date > $1.date }
        return MonthSummary(
            purchases: entries,
            paid: Int64(clamping: paid),
            spent: Int64(clamping: spent),
            income: Int64(clamping: income)
        )
    }

    func spent(in month: Date, calendar: Calendar) -> Int64 {
        summary(in: month, calendar: calendar).spent
    }
}
