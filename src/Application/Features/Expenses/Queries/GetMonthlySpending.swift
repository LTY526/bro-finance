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
    /// The end is exclusive, including when a transaction lands exactly at midnight.
    func monthInterval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        guard let month = calendar.dateInterval(of: .month, for: date) else {
            return DateInterval(start: date, duration: 0)
        }
        guard monthStartDay != 1 else { return month }
        let offset = calendar.component(.day, from: date) < monthStartDay ? -1 : 0
        guard let first = calendar.date(byAdding: .month, value: offset, to: month.start),
              let next = calendar.date(byAdding: .month, value: 1, to: first),
              let start = calendar.date(byAdding: .day, value: monthStartDay - 1, to: first),
              let end = calendar.date(byAdding: .day, value: monthStartDay - 1, to: next) else { return month }
        return DateInterval(start: calendar.startOfDay(for: start), end: calendar.startOfDay(for: end))
    }

    func shiftedMonth(from date: Date, by delta: Int, calendar: Calendar = .current) -> Date {
        let start = monthInterval(containing: date, calendar: calendar).start
        return calendar.date(byAdding: .month, value: delta, to: start) ?? start
    }

    func monthLabel(containing date: Date, calendar: Calendar = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = calendar.locale ?? .current
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let cycle = monthInterval(containing: date, calendar: calendar)
        if monthStartDay == 1 {
            formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
            return formatter.string(from: date)
        }
        let last = calendar.date(byAdding: .day, value: -1, to: cycle.end) ?? cycle.start
        formatter.dateFormat = calendar.isDate(cycle.start, equalTo: last, toGranularity: .year)
            ? "d MMM" : "d MMM yyyy"
        let firstLabel = formatter.string(from: cycle.start)
        formatter.dateFormat = "d MMM yyyy"
        return firstLabel + " – " + formatter.string(from: last)
    }

    func summary(in month: Date, calendar: Calendar) -> MonthSummary {
        let interval = monthInterval(containing: month, calendar: calendar)
        return transactionSummary(
            purchases.reversed().filter { $0.date >= interval.start && $0.date < interval.end },
            calendar: calendar
        )
    }

    func transactionSummary(_ purchases: [Purchase], calendar: Calendar = .current) -> MonthSummary {
        var paid: Int128 = 0
        var spent: Int128 = 0
        var income: Int128 = 0
        for purchase in purchases {
            let sourceCurrency = currency(for: purchase.accountID)
            switch purchase.kind {
            case .expense:
                paid += Int128(convert(
                    purchase.total, from: sourceCurrency, to: currencyCode, on: purchase.date,
                    purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                    calendar: calendar
                ))
                spent += Int128(convert(
                    purchase.netCost, from: sourceCurrency, to: currencyCode, on: purchase.date,
                    purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                    calendar: calendar
                ))
                if purchase.repaymentSurplus > 0 {
                    income += Int128(convert(
                        purchase.repaymentSurplus, from: sourceCurrency, to: currencyCode, on: purchase.date,
                        purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                        calendar: calendar
                    ))
                }
            case .income:
                income += Int128(convert(
                    purchase.total, from: sourceCurrency, to: currencyCode, on: purchase.date,
                    purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                    calendar: calendar
                ))
            case .transfer:
                switch transferAccountingEffect(for: purchase, calendar: calendar) {
                case .neutral:
                    break
                case .expense(_, let baseAmount):
                    paid += Int128(baseAmount)
                    spent += Int128(baseAmount)
                case .income(let baseAmount):
                    income += Int128(baseAmount)
                }
            }
        }
        return MonthSummary(
            purchases: purchases.sorted { $0.date > $1.date },
            paid: Int64(clamping: paid),
            spent: Int64(clamping: spent),
            income: Int64(clamping: income)
        )
    }

    func spent(in month: Date, calendar: Calendar) -> Int64 {
        summary(in: month, calendar: calendar).spent
    }

    func repayments(in month: Date, calendar: Calendar = .current) -> [HomeRepayment] {
        let interval = monthInterval(containing: month, calendar: calendar)
        let names = Dictionary(
            accounts.map { ($0.id, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        var items: [HomeRepayment] = []
        for purchase in purchases where purchase.kind == .expense {
            for repayment in purchase.repayments
            where repayment.date >= interval.start && repayment.date < interval.end {
                guard let share = purchase.shares.first(where: { $0.id == repayment.shareID }) else { continue }
                let receivedCurrency = currency(for: repayment.accountID)
                items.append(HomeRepayment(
                    id: repayment.id,
                    purchaseID: purchase.id,
                    purchaseTitle: purchase.title,
                    friendName: share.name,
                    accountID: repayment.accountID,
                    accountName: names[repayment.accountID] ?? "Unknown account",
                    date: repayment.date,
                    amount: repayment.creditedAmount ?? repayment.amount,
                    currencyCode: receivedCurrency
                ))
            }
        }
        return items.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.id.uuidString > rhs.id.uuidString
        }
    }
}

public struct HomeRepayment: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let purchaseID: UUID
    public let purchaseTitle: String
    public let friendName: String
    public let accountID: UUID
    public let accountName: String
    public let date: Date
    public let amount: Int64
    public let currencyCode: String

    public init(
        id: UUID,
        purchaseID: UUID,
        purchaseTitle: String,
        friendName: String,
        accountID: UUID,
        accountName: String,
        date: Date,
        amount: Int64,
        currencyCode: String
    ) {
        self.id = id
        self.purchaseID = purchaseID
        self.purchaseTitle = purchaseTitle
        self.friendName = friendName
        self.accountID = accountID
        self.accountName = accountName
        self.date = date
        self.amount = amount
        self.currencyCode = currencyCode
    }
}
