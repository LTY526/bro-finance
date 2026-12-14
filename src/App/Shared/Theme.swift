import SwiftUI

extension Color {
    @MainActor
    static var financeAccent: Color { StyleDebugStore.shared.accentColor }
    static let financePaper = Color("Paper")
    static let financeCard = Color("Card")
}

extension RegistryTheme {
    @MainActor
    static var finance: RegistryTheme {
        finance(using: .shared)
    }

    @MainActor
    static func finance(using styleDebug: StyleDebugStore) -> RegistryTheme {
        RegistryTheme(
            accent: styleDebug.accentColor,
            onAccent: styleDebug.onAccentColor,
            surface: .financeCard,
            border: .primary.opacity(0.06),
            positive: styleDebug.accentColor,
            metrics: RegistryMetrics(
                controlRadius: 15,
                cardRadius: CGFloat(styleDebug.cardCornerRadius)
            ),
            fontDesign: .rounded
        )
    }
}

enum ExpenseCategory {
    static let names = CategoryCatalog.groups(for: .expense).map(\.name)

    static func icon(for category: String) -> String {
        CategoryCatalog.icon(for: category)
    }
}
