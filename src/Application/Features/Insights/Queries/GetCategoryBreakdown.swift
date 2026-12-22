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
    public let entryAmounts: [UUID: Int64]
    public let entryCategories: [UUID: String]

    public init(
        parent: String,
        spent: Int64,
        shareOfTotal: Double,
        subcategories: [SubcategorySpend],
        purchases: [Purchase],
        entryAmounts: [UUID: Int64] = [:],
        entryCategories: [UUID: String] = [:]
    ) {
        self.parent = parent
        self.spent = spent
        self.shareOfTotal = shareOfTotal
        self.subcategories = subcategories
        self.purchases = purchases
        self.entryAmounts = entryAmounts
        self.entryCategories = entryCategories
    }
}

private struct BreakdownEntry {
    let purchase: Purchase
    let parent: String
    let fullCategory: String
    let amount: Int64
}

extension Ledger {
    public func categoryBreakdown(in month: Date, calendar: Calendar = .current) -> [CategorySpend] {
        categoryBreakdown(for: summary(in: month, calendar: calendar), calendar: calendar)
    }

    public func incomeCategoryBreakdown(in month: Date, calendar: Calendar = .current) -> [CategorySpend] {
        incomeCategoryBreakdown(for: summary(in: month, calendar: calendar), calendar: calendar)
    }

    func categoryBreakdown(for summary: MonthSummary, calendar: Calendar = .current) -> [CategorySpend] {
        guard summary.spent > 0 else { return [] }
        let entries = summary.purchases.compactMap { purchase -> BreakdownEntry? in
            if purchase.kind == .expense {
                let cost = convert(
                    purchase.netCost, from: currency(for: purchase.accountID), to: currencyCode, on: purchase.date,
                    purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                    calendar: calendar
                )
                guard cost > 0 else { return nil }
                let parent = String(purchase.category.prefix { $0 != "/" })
                return BreakdownEntry(purchase: purchase, parent: parent, fullCategory: purchase.category, amount: cost)
            }
            if purchase.kind == .transfer,
               case .expense(let category, let baseAmount) = transferAccountingEffect(for: purchase, calendar: calendar),
               baseAmount > 0 {
                let parent = String(category.prefix { $0 != "/" })
                return BreakdownEntry(purchase: purchase, parent: parent, fullCategory: category, amount: baseAmount)
            }
            return nil
        }
        return Self.groupBreakdown(entries)
    }

    public func incomeCategoryBreakdown(for summary: MonthSummary, calendar: Calendar = .current) -> [CategorySpend] {
        guard summary.income > 0 else { return [] }
        let entries = summary.purchases.compactMap { purchase -> BreakdownEntry? in
            let sourceCurrency = currency(for: purchase.accountID)
            switch purchase.kind {
            case .income:
                let base = convert(
                    purchase.total, from: sourceCurrency, to: currencyCode, on: purchase.date,
                    purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                    calendar: calendar
                )
                guard base > 0 else { return nil }
                let parent = String(purchase.category.prefix { $0 != "/" })
                return BreakdownEntry(purchase: purchase, parent: parent, fullCategory: purchase.category, amount: base)
            case .transfer:
                guard case .income(let baseAmount) = transferAccountingEffect(for: purchase, calendar: calendar),
                      baseAmount > 0 else { return nil }
                let category = purchase.category.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Transfer"
                    : purchase.category
                let parent = String(category.prefix { $0 != "/" })
                return BreakdownEntry(purchase: purchase, parent: parent, fullCategory: category, amount: baseAmount)
            case .expense:
                guard purchase.repaymentSurplus > 0 else { return nil }
                let base = convert(
                    purchase.repaymentSurplus, from: sourceCurrency, to: currencyCode, on: purchase.date,
                    purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                    calendar: calendar
                )
                guard base > 0 else { return nil }
                return BreakdownEntry(
                    purchase: purchase,
                    parent: "Repayment surplus",
                    fullCategory: "Repayment surplus",
                    amount: base
                )
            }
        }
        return Self.groupBreakdown(entries)
    }

    private static func groupBreakdown(_ entries: [BreakdownEntry]) -> [CategorySpend] {
        guard !entries.isEmpty else { return [] }
        // Keep the denominator wide even if an extreme exchange rate saturates the displayed total.
        let total = entries.reduce(into: Int128(0)) { $0 += Int128($1.amount) }
        guard total > 0 else { return [] }
        // Grouping preserves the summary's newest-first order within every drill-down.
        return Dictionary(grouping: entries, by: \.parent).map { parent, items in
            let subtotalParent = items.reduce(into: Int128(0)) { $0 += Int128($1.amount) }
            let paths = Dictionary(grouping: items, by: \.fullCategory)
            let children = paths.compactMap { path, grouped -> SubcategorySpend? in
                // Show unassigned entries alongside named children only when both exist.
                if path == parent && paths.count == 1 { return nil }
                let name = path == parent ? "No subcategory" : String(path.dropFirst(parent.count + 1))
                let subtotal = grouped.reduce(into: Int128(0)) { $0 += Int128($1.amount) }
                return SubcategorySpend(name: name, fullCategory: path, spent: Int64(clamping: subtotal),
                                        shareOfParent: Double(subtotal) / Double(subtotalParent),
                                        purchases: grouped.map(\.purchase))
            }.sorted { $0.spent == $1.spent ? $0.fullCategory < $1.fullCategory : $0.spent > $1.spent }
            let amountsByID = Dictionary(items.map { ($0.purchase.id, $0.amount) }, uniquingKeysWith: { first, _ in first })
            let categoriesByID = Dictionary(items.map { ($0.purchase.id, $0.fullCategory) }, uniquingKeysWith: { first, _ in first })
            return CategorySpend(parent: parent, spent: Int64(clamping: subtotalParent),
                                 shareOfTotal: Double(subtotalParent) / Double(total),
                                 subcategories: children, purchases: items.map(\.purchase),
                                 entryAmounts: amountsByID, entryCategories: categoriesByID)
        }.sorted { $0.spent == $1.spent ? $0.parent < $1.parent : $0.spent > $1.spent }
    }
}
