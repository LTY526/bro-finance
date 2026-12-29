import SwiftUI

// Temporary thin forwarding aliases during T01; mechanical BroColor.* rename happens in T02.
extension Color {
    @MainActor
    static var financeAccent: Color { BroColor.accent }
    @MainActor
    static var financeHeroSurface: Color { BroColor.heroSurface }
    @MainActor
    static var financeHeroHighlight: Color { BroColor.heroHighlight }
    @MainActor
    static var financePaper: Color { BroColor.paper }
    @MainActor
    static var financeCard: Color { BroColor.card }
}

extension BroTheme {
    @MainActor
    static var finance: BroTheme {
        finance(appearance: .shared, styleDebug: .shared)
    }

    @MainActor
    static func finance(appearance: AppearanceStore, styleDebug: StyleDebugStore = .shared) -> BroTheme {
        let usesOverride = styleDebug.showOverlay && styleDebug.accentPreset != .evergreen
        return BroTheme.from(
            palette: appearance.preset.palette,
            accentOverride: usesOverride ? styleDebug.accentColor : nil,
            onAccentOverride: usesOverride ? styleDebug.onAccentColor : nil,
            cardRadius: CGFloat(styleDebug.cardCornerRadius)
        )
    }

    @MainActor
    static func finance(using styleDebug: StyleDebugStore) -> BroTheme {
        BroTheme.from(
            palette: BroActivePalette.shared.palette,
            accentOverride: styleDebug.accentColor,
            onAccentOverride: styleDebug.onAccentColor,
            cardRadius: CGFloat(styleDebug.cardCornerRadius)
        )
    }
}

enum ExpenseCategory {
    static let names = CategoryCatalog.groups(for: .expense).map(\.name)

    static func icon(for category: String) -> String {
        CategoryCatalog.icon(for: category)
    }
}
