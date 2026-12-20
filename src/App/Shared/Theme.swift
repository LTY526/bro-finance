import SwiftUI

extension Color {
    @MainActor
    static var financeAccent: Color {
        AppearanceStore.shared.resolvedAccent(styleDebug: StyleDebugStore.shared)
    }
    @MainActor
    static var financeHeroSurface: Color {
        AppearanceStore.shared.heroSurfaceColor
    }
    @MainActor
    static var financeHeroHighlight: Color {
        AppearanceStore.shared.heroHighlightColor
    }
    @MainActor
    static var financePaper: Color {
        AppearanceStore.shared.paperColor
    }
    @MainActor
    static var financeCard: Color {
        AppearanceStore.shared.cardColor
    }
}

extension RegistryTheme {
    @MainActor
    static var finance: RegistryTheme {
        finance(appearance: .shared, styleDebug: .shared)
    }

    @MainActor
    static func finance(appearance: AppearanceStore, styleDebug: StyleDebugStore = .shared) -> RegistryTheme {
        let accent = appearance.resolvedAccent(styleDebug: styleDebug)
        return RegistryTheme(
            accent: accent,
            onAccent: appearance.resolvedOnAccent(styleDebug: styleDebug),
            surface: appearance.cardColor,
            border: .primary.opacity(0.06),
            positive: accent,
            metrics: RegistryMetrics(
                controlRadius: 15,
                cardRadius: CGFloat(styleDebug.cardCornerRadius)
            ),
            fontDesign: .rounded
        )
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
