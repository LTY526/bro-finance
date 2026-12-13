import SwiftUI

extension Color {
    static let financeAccent = Color.accentColor
    static let financePaper = Color("Paper")
    static let financeCard = Color("Card")
}

extension RegistryTheme {
    static let finance = RegistryTheme(
        accent: .financeAccent,
        onAccent: Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 0.03, green: 0.19, blue: 0.15, alpha: 1) : .white
        }),
        surface: .financeCard,
        border: .primary.opacity(0.06),
        positive: .financeAccent,
        metrics: RegistryMetrics(controlRadius: 15, cardRadius: 22),
        fontDesign: .rounded
    )
}

enum ExpenseCategory {
    private static let items = [
        ("Food", "fork.knife"), ("Groceries", "basket.fill"), ("Transport", "car.fill"),
        ("Shopping", "bag.fill"), ("Home", "house.fill"), ("Bills", "doc.text.fill"),
        ("Travel", "airplane"), ("Health", "heart.fill"), ("Entertainment", "ticket.fill"),
        ("Other", "square.grid.2x2.fill")
    ]
    static let names = items.map(\.0)

    static func icon(for category: String) -> String {
        items.first { $0.0 == category }?.1 ?? "tag.fill"
    }
}
