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
    static let names = CategoryCatalog.groups(for: .expense).map(\.name)

    static func icon(for category: String) -> String {
        CategoryCatalog.icon(for: category)
    }
}
