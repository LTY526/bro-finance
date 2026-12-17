import Domain
import Foundation

enum CategoryCatalog {
    private static let transfer = CategoryGroupDefinition(
        kind: .transfer, name: "Transfer", icon: "arrow.left.arrow.right"
    )

    private static let parentIcons: [String: String] = {
        var map: [String: String] = [
            // Legacy v0.1 top-level category names
            "transport": "car.fill",
            "shopping": "bag.fill",
            "travel": "airplane"
        ]
        for group in CategoryGroupDefinition.defaultGroups + [transfer] {
            map[group.name.lowercased()] = group.icon
        }
        return map
    }()

    private static let subcategoryIcons: [String: String] = [
        // Food
        "breakfast": "sunrise.fill",
        "lunch": "takeoutbag.and.cup.and.straw.fill",
        "dinner": "moon.stars.fill",
        "coffee": "cup.and.saucer.fill",
        "snacks": "popcorn.fill",
        "groceries": "basket.fill",
        // Transportation
        "bus": "bus.fill",
        "subway": "tram.fill",
        "taxi": "car.side.fill",
        "car": "car.fill",
        "plane": "airplane",
        "parking": "parkingsign.circle.fill",
        // Apparel
        "clothing": "tshirt.fill",
        "shoes": "shoe.fill",
        "accessories": "eyeglasses",
        // Health
        "doctor": "stethoscope",
        "pharmacy": "pills.fill",
        "fitness": "figure.run",
        // Home
        "rent": "key.fill",
        "utilities": "bolt.fill",
        "supplies": "shippingbox.fill",
        // Bills
        "phone": "phone.fill",
        "internet": "wifi",
        "insurance": "shield.fill",
        // Entertainment
        "movies": "film.fill",
        "games": "gamecontroller.fill",
        "music": "music.note",
        // Software
        "apps": "app.fill",
        "cloud": "icloud.fill",
        "ai": "sparkles"
    ]

    static func groups(
        for kind: Purchase.Kind,
        in ledger: Ledger = Ledger(),
        includeDisabled: Bool = false
    ) -> [CategoryGroupDefinition] {
        if kind == .transfer { return [transfer] }
        let matching = ledger.categories.filter { $0.kind == kind }
        if includeDisabled { return matching }
        return matching.compactMap { group in
            guard !group.isDisabled else { return nil }
            return CategoryGroupDefinition(
                id: group.id,
                kind: group.kind,
                name: group.name,
                icon: group.icon,
                subcategories: group.enabledSubcategories,
                isDisabled: false,
                disabledSubcategories: []
            )
        }
    }

    static func format(parent: String, sub: String?) -> String {
        let cleanParent = parent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cleanSub = sub?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanSub.isEmpty else {
            return cleanParent
        }
        return "\(cleanParent)/\(cleanSub)"
    }

    static func parse(_ value: String) -> (parent: String, sub: String?) {
        let parts = value.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let parent = parts.first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        guard parts.count > 1 else { return (parent, nil) }
        let sub = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
        return (parent, sub.isEmpty ? nil : sub)
    }

    static func isUncategorized(_ category: String) -> Bool {
        Purchase.isUncategorizedCategory(category)
    }

    static func icon(for category: String, in ledger: Ledger = Ledger(), kind: Purchase.Kind? = nil) -> String {
        if isUncategorized(category) {
            return "questionmark.circle"
        }
        let parsed = parse(category)
        let group = ledger.categories.first {
            (kind == nil || $0.kind == kind) && $0.name.caseInsensitiveCompare(parsed.parent) == .orderedSame
        }
        if let sub = parsed.sub, let icon = subcategoryIcons[sub.lowercased()] {
            return icon
        }
        if let group { return group.icon }
        if let icon = parentIcons[parsed.parent.lowercased()] {
            return icon
        }
        if let icon = subcategoryIcons[parsed.parent.lowercased()] {
            return icon
        }
        return "tag.fill"
    }
}
