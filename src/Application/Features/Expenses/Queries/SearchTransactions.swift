import Domain
import Foundation

public struct TransactionFilter: Equatable, Sendable {
    public var query: String
    public var kinds: Set<Purchase.Kind>
    public var accountIDs: Set<UUID>
    public var category: String?
    public var tag: String?
    public var startDate: Date?
    public var endDate: Date?
    public var minAmount: Int64?
    public var maxAmount: Int64?

    public init(query: String = "", kinds: Set<Purchase.Kind> = [], accountIDs: Set<UUID> = [],
                category: String? = nil, tag: String? = nil, startDate: Date? = nil, endDate: Date? = nil,
                minAmount: Int64? = nil, maxAmount: Int64? = nil) {
        self.query = query
        self.kinds = kinds
        self.accountIDs = accountIDs
        self.category = category
        self.tag = tag
        self.startDate = startDate
        self.endDate = endDate
        self.minAmount = minAmount
        self.maxAmount = maxAmount
    }
}

public struct TransactionSearchResult: Sendable {
    public let purchases: [Purchase]
    public let totalSpent: Int64
    public let totalIncome: Int64
}

public extension Ledger {
    var allTags: [String] {
        Purchase.normalizeTags(purchases.flatMap(\.tags)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    func searchTransactions(_ filter: TransactionFilter, calendar: Calendar = .current) -> TransactionSearchResult {
        let query = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = filter.startDate.map { calendar.startOfDay(for: $0) }
        let end = filter.endDate.flatMap { calendar.dateInterval(of: .day, for: $0)?.end }
        let names = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        let matches = purchases.reversed().filter { item in
            if let start, item.date < start { return false }
            if let end, item.date >= end { return false }
            if !filter.kinds.isEmpty && !filter.kinds.contains(item.kind) { return false }
            if let category = filter.category, item.category != category,
               category.contains("/") || !item.category.hasPrefix(category + "/") { return false }
            if let tag = filter.tag, !item.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                return false
            }
            if filter.minAmount != nil || filter.maxAmount != nil {
                let amount = convert(
                    item.total, from: currency(for: item.accountID), to: currencyCode, on: item.date,
                    purchaseTotal: item.total, originalCurrency: item.originalCurrency, originalTotal: item.originalTotal, calendar: calendar
                )
                if let min = filter.minAmount, amount < min { return false }
                if let max = filter.maxAmount, amount > max { return false }
            }
            if query.isEmpty && filter.accountIDs.isEmpty { return true }
            var ids = [item.accountID]
            if let destination = item.destinationAccountID { ids.append(destination) }
            ids.append(contentsOf: item.repayments.map(\.accountID))
            if !filter.accountIDs.isEmpty && filter.accountIDs.isDisjoint(with: ids) { return false }
            guard !query.isEmpty else { return true }
            var fields = [item.title, item.category, item.category.replacingOccurrences(of: "/", with: " "), item.kind.rawValue]
            fields.append(contentsOf: ids.compactMap { names[$0] })
            fields.append(contentsOf: item.shares.map(\.name))
            fields.append(contentsOf: item.tags.map { "#" + $0 })
            return fields.contains { $0.localizedCaseInsensitiveContains(query) }
        }
        let summary = transactionSummary(matches, calendar: calendar)
        return TransactionSearchResult(purchases: summary.purchases, totalSpent: summary.spent, totalIncome: summary.income)
    }
}
