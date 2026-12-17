import Domain
import Foundation

public struct SubcategorySpend: Identifiable, Sendable, Equatable {
    public var id: String { fullCategory }
    public let name: String
    public let fullCategory: String
    public let spent: Int64
    public let shareOfParent: Double
    public var transactionCount: Int { purchases.count }
    public let purchases: [Purchase]
}

public struct CategorySpend: Identifiable, Sendable, Equatable {
    public var id: String { parent }
    public let parent: String
    public let spent: Int64
    public let shareOfTotal: Double
    public var transactionCount: Int { purchases.count }
    public let subcategories: [SubcategorySpend]
    public let purchases: [Purchase]
}

private struct Expense {
    let purchase: Purchase
    let parent: String
    let fullCategory: String
    let cost: Int64
}

extension Ledger {
    public func categoryBreakdown(in month: Date, calendar: Calendar = .current) -> [CategorySpend] {
        categoryBreakdown(for: summary(in: month, calendar: calendar))
    }

    func categoryBreakdown(for summary: MonthSummary) -> [CategorySpend] {
        guard summary.spent > 0 else { return [] }
        let expenses = summary.purchases.compactMap { purchase -> Expense? in
            if purchase.kind == .expense {
                let cost = convert(purchase.netCost, from: currency(for: purchase.accountID), to: currencyCode)
                guard cost > 0 else { return nil }
                let parent = String(purchase.category.prefix { $0 != "/" })
                return Expense(purchase: purchase, parent: parent, fullCategory: purchase.category, cost: cost)
            }
            if purchase.kind == .transfer,
               case .expense(let category, let baseAmount) = transferAccountingEffect(for: purchase),
               baseAmount > 0 {
                let parent = String(category.prefix { $0 != "/" })
                return Expense(purchase: purchase, parent: parent, fullCategory: category, cost: baseAmount)
            }
            return nil
        }

        // Keep the denominator wide even if an extreme exchange rate saturates the displayed total.
        let total = expenses.reduce(into: Int128(0)) { $0 += Int128($1.cost) }
        // Grouping preserves the summary's newest-first order within every drill-down.
        return Dictionary(grouping: expenses, by: \.parent).map { parent, items in
            let spent = items.reduce(into: Int128(0)) { $0 += Int128($1.cost) }
            let paths = Dictionary(grouping: items, by: \.fullCategory)
            let children = paths.compactMap { path, entries -> SubcategorySpend? in
                // Show unassigned spending alongside named children only when both exist.
                if path == parent && paths.count == 1 { return nil }
                let name = path == parent ? "No subcategory" : String(path.dropFirst(parent.count + 1))
                let subtotal = entries.reduce(into: Int128(0)) { $0 += Int128($1.cost) }
                return SubcategorySpend(name: name, fullCategory: path, spent: Int64(clamping: subtotal),
                                        shareOfParent: Double(subtotal) / Double(spent),
                                        purchases: entries.map(\.purchase))
            }.sorted { $0.spent == $1.spent ? $0.fullCategory < $1.fullCategory : $0.spent > $1.spent }
            return CategorySpend(parent: parent, spent: Int64(clamping: spent),
                                 shareOfTotal: Double(spent) / Double(total),
                                 subcategories: children, purchases: items.map(\.purchase))
        }.sorted { $0.spent == $1.spent ? $0.parent < $1.parent : $0.spent > $1.spent }
    }
}
