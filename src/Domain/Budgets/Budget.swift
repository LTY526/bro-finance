import Foundation

/// A recurring monthly limit in the ledger's base currency. A nil category covers all expenses.
public struct Budget: Identifiable, Codable, Sendable, Equatable {
    public static let allowedLimits = 1...moneyLimit

    public let id: UUID
    public var category: String?
    public var limit: Int64
    var revision: UUID?

    public init(id: UUID = UUID(), category: String? = nil, limit: Int64) {
        self.id = id
        self.category = category
        self.limit = limit
    }

    static func validate(_ budgets: [Self], categories: [CategoryGroupDefinition], ids: inout Set<UUID>) throws {
        guard !budgets.isEmpty else { return }
        let parents = Set(categories.filter { $0.kind == .expense }.map { $0.name.lowercased() })
        var scopes = Set<String?>()
        for budget in budgets {
            guard ids.insert(budget.id).inserted else { throw LedgerError.staleEdit }
            guard allowedLimits.contains(budget.limit) else {
                throw LedgerError.invalid("Enter a positive monthly limit within the amount limit.")
            }
            if let name = budget.category {
                guard !name.isEmpty, name == name.trimmed, !name.contains("/"), parents.contains(name.lowercased()) else {
                    throw LedgerError.invalid("Choose a parent expense category.")
                }
            }
            guard scopes.insert(budget.category?.lowercased()).inserted else {
                throw LedgerError.invalid("A monthly budget already exists for this scope.")
            }
        }
    }
}
