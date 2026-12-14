import Domain
import Foundation

struct CategoryGroup: Identifiable, Hashable, Sendable {
    let name: String
    let icon: String
    let subcategories: [String]

    var id: String { name }
}

enum CategoryCatalog {
    static let expenseGroups: [CategoryGroup] = [
        CategoryGroup(name: "Food", icon: "fork.knife", subcategories: [
            "Breakfast", "Lunch", "Dinner", "Coffee", "Snacks", "Groceries"
        ]),
        CategoryGroup(name: "Transportation", icon: "car.fill", subcategories: [
            "Bus", "Subway", "Taxi", "Car", "Plane", "Parking"
        ]),
        CategoryGroup(name: "Apparel", icon: "tshirt.fill", subcategories: [
            "Clothing", "Shoes", "Accessories"
        ]),
        CategoryGroup(name: "Health", icon: "heart.fill", subcategories: [
            "Doctor", "Pharmacy", "Fitness"
        ]),
        CategoryGroup(name: "Home", icon: "house.fill", subcategories: [
            "Rent", "Utilities", "Supplies"
        ]),
        CategoryGroup(name: "Bills", icon: "doc.text.fill", subcategories: [
            "Phone", "Internet", "Insurance"
        ]),
        CategoryGroup(name: "Entertainment", icon: "ticket.fill", subcategories: [
            "Movies", "Games", "Music"
        ]),
        CategoryGroup(name: "Software", icon: "laptopcomputer", subcategories: [
            "Apps", "Cloud", "AI"
        ]),
        CategoryGroup(name: "Gift", icon: "gift.fill", subcategories: []),
        CategoryGroup(name: "Other", icon: "square.grid.2x2.fill", subcategories: [])
    ]

    static let incomeGroups: [CategoryGroup] = [
        CategoryGroup(name: "Salary", icon: "banknote.fill", subcategories: []),
        CategoryGroup(name: "Bonus", icon: "star.circle.fill", subcategories: []),
        CategoryGroup(name: "Allowance", icon: "dollarsign.circle.fill", subcategories: []),
        CategoryGroup(name: "Dividend", icon: "chart.line.uptrend.xyaxis", subcategories: []),
        CategoryGroup(name: "Refund", icon: "arrow.uturn.backward.circle.fill", subcategories: []),
        CategoryGroup(name: "Other", icon: "square.grid.2x2.fill", subcategories: [])
    ]

    static let transferGroups: [CategoryGroup] = [
        CategoryGroup(name: "Transfer", icon: "arrow.left.arrow.right", subcategories: [])
    ]

    private static let parentIcons: [String: String] = {
        var map: [String: String] = [
            // Legacy v0.1 top-level category names
            "transport": "car.fill",
            "shopping": "bag.fill",
            "travel": "airplane"
        ]
        for group in expenseGroups + incomeGroups + transferGroups {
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

    static func groups(for kind: Purchase.Kind) -> [CategoryGroup] {
        switch kind {
        case .expense: expenseGroups
        case .income: incomeGroups
        case .transfer: transferGroups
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

    static func icon(for category: String) -> String {
        let parsed = parse(category)
        if let sub = parsed.sub, let icon = subcategoryIcons[sub.lowercased()] {
            return icon
        }
        if let icon = parentIcons[parsed.parent.lowercased()] {
            return icon
        }
        if let icon = subcategoryIcons[parsed.parent.lowercased()] {
            return icon
        }
        return "tag.fill"
    }
}
