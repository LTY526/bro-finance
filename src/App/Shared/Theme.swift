import SwiftUI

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
