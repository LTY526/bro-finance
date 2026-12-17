import Foundation

public struct CategoryGroupDefinition: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let kind: Purchase.Kind
    public internal(set) var name: String
    public internal(set) var icon: String
    public internal(set) var subcategories: [String]
    public internal(set) var isDisabled: Bool
    public internal(set) var disabledSubcategories: [String]

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, icon, subcategories, isDisabled, disabledSubcategories
    }

    public init(
        id: UUID = UUID(),
        kind: Purchase.Kind,
        name: String,
        icon: String,
        subcategories: [String] = [],
        isDisabled: Bool = false,
        disabledSubcategories: [String] = []
    ) {
        self.id = id
        self.kind = kind
        self.name = name.trimmed
        self.icon = icon.trimmed
        self.subcategories = subcategories.map(\.trimmed)
        self.isDisabled = isDisabled
        self.disabledSubcategories = disabledSubcategories.map(\.trimmed)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(Purchase.Kind.self, forKey: .kind)
        name = try container.decode(String.self, forKey: .name)
        icon = try container.decode(String.self, forKey: .icon)
        subcategories = try container.decode([String].self, forKey: .subcategories)
        isDisabled = try container.decodeIfPresent(Bool.self, forKey: .isDisabled) ?? false
        disabledSubcategories = (try container.decodeIfPresent([String].self, forKey: .disabledSubcategories) ?? []).map(\.trimmed)
    }

    public func isSubcategoryDisabled(_ sub: String) -> Bool {
        disabledSubcategories.contains { $0.caseInsensitiveCompare(sub) == .orderedSame }
    }

    public var enabledSubcategories: [String] {
        subcategories.filter { !isSubcategoryDisabled($0) }
    }

    public var paths: [String] {
        [name] + subcategories.map { name + "/" + $0 }
    }

    public static let defaultGroups: [Self] = [
        .init(kind: .expense, name: "Food", icon: "fork.knife", subcategories: [
            "Breakfast", "Lunch", "Dinner", "Coffee", "Snacks", "Groceries"
        ]),
        .init(kind: .expense, name: "Transportation", icon: "car.fill", subcategories: [
            "Bus", "Subway", "Taxi", "Car", "Plane", "Parking"
        ]),
        .init(kind: .expense, name: "Apparel", icon: "tshirt.fill", subcategories: [
            "Clothing", "Shoes", "Accessories"
        ]),
        .init(kind: .expense, name: "Health", icon: "heart.fill", subcategories: [
            "Doctor", "Pharmacy", "Fitness"
        ]),
        .init(kind: .expense, name: "Home", icon: "house.fill", subcategories: [
            "Rent", "Utilities", "Supplies"
        ]),
        .init(kind: .expense, name: "Bills", icon: "doc.text.fill", subcategories: [
            "Phone", "Internet", "Insurance"
        ]),
        .init(kind: .expense, name: "Entertainment", icon: "ticket.fill", subcategories: [
            "Movies", "Games", "Music"
        ]),
        .init(kind: .expense, name: "Software", icon: "laptopcomputer", subcategories: [
            "Apps", "Cloud", "AI"
        ]),
        .init(kind: .expense, name: "Gift", icon: "gift.fill", subcategories: []),
        .init(kind: .expense, name: "Other", icon: "square.grid.2x2.fill", subcategories: []),
        .init(kind: .income, name: "Salary", icon: "banknote.fill", subcategories: []),
        .init(kind: .income, name: "Bonus", icon: "star.circle.fill", subcategories: []),
        .init(kind: .income, name: "Allowance", icon: "dollarsign.circle.fill", subcategories: []),
        .init(kind: .income, name: "Dividend", icon: "chart.line.uptrend.xyaxis", subcategories: []),
        .init(kind: .income, name: "Refund", icon: "arrow.uturn.backward.circle.fill", subcategories: []),
        .init(kind: .income, name: "Other", icon: "square.grid.2x2.fill", subcategories: [])
    ]

    static func validate(_ groups: [Self]) throws {
        guard groups.contains(where: { $0.kind == .expense && !$0.isDisabled }),
              groups.contains(where: { $0.kind == .income && !$0.isDisabled }) else {
            throw LedgerError.invalid("Keep at least one enabled expense and one enabled income category.")
        }
        var ids = Set<UUID>()
        var names = Set<String>()
        for group in groups {
            guard group.kind != .transfer, ids.insert(group.id).inserted, !group.icon.trimmed.isEmpty else {
                throw LedgerError.invalid("Choose an icon and a unique expense or income category.")
            }
            guard names.insert(group.kind.rawValue + "/" + group.name.lowercased()).inserted else {
                throw LedgerError.invalid("A category with that name already exists.")
            }
            var children = Set<String>()
            for name in [group.name] + group.subcategories {
                guard !name.isEmpty, name == name.trimmed, !name.contains("/") else {
                    throw LedgerError.invalid("Enter a name without a slash.")
                }
                guard name.caseInsensitiveCompare(Purchase.uncategorizedCategory) != .orderedSame else {
                    throw LedgerError.invalid("“\(Purchase.uncategorizedCategory)” is reserved for uncategorized transactions.")
                }
            }
            for child in group.subcategories where !children.insert(child.lowercased()).inserted {
                throw LedgerError.invalid("A subcategory with that name already exists.")
            }
            var seenDisabled = Set<String>()
            for disabled in group.disabledSubcategories {
                guard !disabled.isEmpty, disabled == disabled.trimmed,
                      children.contains(disabled.lowercased()),
                      seenDisabled.insert(disabled.lowercased()).inserted else {
                    throw LedgerError.invalid("Disabled subcategories must match distinct existing subcategories.")
                }
            }
        }
    }
}

/// A single committed path change can also apply to a transaction still being edited.
public struct CategoryChange: Sendable {
    let kind: Purchase.Kind
    let source: String
    let destination: String
    var preserveChildren = false
    var revisions: [UUID: (old: UUID?, new: UUID)] = [:]

    public static func none(kind: Purchase.Kind, path: String) -> Self {
        Self(kind: kind, source: path, destination: path)
    }

    func replacement(for path: String) -> String? {
        guard source != destination else { return nil }
        guard path == source || (!source.contains("/") && path.hasPrefix(source + "/")) else { return nil }
        return preserveChildren ? destination + path.dropFirst(source.count) : destination
    }

    func apply(to purchase: inout Purchase) {
        let path = purchase.category
        guard purchase.kind == kind, let updated = replacement(for: path) else { return }
        purchase.category = updated
        if purchase.title == path { purchase.title = purchase.category }
    }

    public func syncDraft(_ draft: inout Purchase) {
        apply(to: &draft)
        // Only advance a current draft across this edit, never revive an already stale draft.
        if let revision = revisions[draft.id], draft.revision == revision.old {
            draft.revision = revision.new
        }
    }
}
