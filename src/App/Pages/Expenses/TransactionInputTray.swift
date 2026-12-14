import Domain
import Foundation
import SwiftUI
import UIKit

@MainActor
final class TrayHaptics {
    static let shared = TrayHaptics()

    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let keyImpactGenerator = UIImpactFeedbackGenerator(style: .light)

    private init() {}

    func prepare() {
        selectionGenerator.prepare()
        keyImpactGenerator.prepare()
    }

    func selection() {
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
    }

    func keyTap() {
        keyImpactGenerator.impactOccurred()
        keyImpactGenerator.prepare()
    }
}

enum TrayLayout {
    static let headerHeight: CGFloat = 44
    /// Matches the native iPhone keyboard height (~292–300pt from the screen bottom,
    /// excluding the 44pt Prev/Next header bar) once paired with the ~34pt home-indicator safe area.
    static let bodyHeight: CGFloat = 264
    static let keypadBottomPadding: CGFloat = 22
    static let scrollBottomPadding: CGFloat = 24
    static let dateBottomPadding: CGFloat = 16
}

enum TransactionTrayField: Hashable, Sendable {
    case date
    case account
    case from
    case to
    case category
    case amount
    case note

    var title: String {
        switch self {
        case .date: "Date"
        case .account: "Account"
        case .from: "From"
        case .to: "To"
        case .category: "Category"
        case .amount: "Amount"
        case .note: "Note"
        }
    }

    static func sequence(for kind: Purchase.Kind, locked: Bool) -> [TransactionTrayField] {
        if locked {
            return kind == .transfer ? [.note] : [.category, .note]
        }
        switch kind {
        case .expense, .income:
            return [.date, .account, .category, .amount, .note]
        case .transfer:
            return [.date, .from, .to, .amount, .note]
        }
    }
}

struct TransactionInputTray: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.registryTheme) private var theme

    let activeField: TransactionTrayField
    @Binding var purchase: Purchase
    @Binding var calculator: CalculatorEngine
    let canStepPrevious: Bool
    let canStepNext: Bool
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    let onSelectAccount: (UUID) -> Void
    let onAddAccount: () -> Void
    let onCategoryCommitted: () -> Void
    let onAmountConfirmed: () -> Void

    @State private var expandedGroup: String?

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            TrayHeaderBar(
                title: activeField.title,
                canStepPrevious: canStepPrevious,
                canStepNext: canStepNext,
                identifierPrefix: "tray",
                onPrevious: onPrevious,
                onNext: onNext,
                onClose: onClose
            )
            Divider()
            trayBody
                .frame(height: TrayLayout.bodyHeight)
        }
        .background {
            Color.financeCard
                .ignoresSafeArea(edges: .bottom)
        }
        .onAppear {
            TrayHaptics.shared.prepare()
            syncExpandedGroup()
        }
        .onChange(of: activeField) { _, _ in
            TrayHaptics.shared.prepare()
            syncExpandedGroup()
        }
        .onChange(of: purchase.kind) { _, _ in
            expandedGroup = nil
        }
    }

    @ViewBuilder
    private var trayBody: some View {
        switch activeField {
        case .date:
            dateTray
        case .account, .from, .to:
            accountTray
        case .category:
            categoryTray
        case .amount:
            CalculatorKeypadView(calculator: $calculator, onConfirm: onAmountConfirmed)
        case .note:
            EmptyView()
        }
    }

    // MARK: - Date Tray

    private var dateTray: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                dateQuickChip("Today", isSelected: calendar.isDateInToday(purchase.date), id: "tray.date.today") {
                    purchase.date = .now
                }
                dateQuickChip("Yesterday", isSelected: calendar.isDateInYesterday(purchase.date), id: "tray.date.yesterday") {
                    if let yesterday = calendar.date(byAdding: .day, value: -1, to: .now) {
                        purchase.date = yesterday
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)

            DatePicker("Date", selection: $purchase.date, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity, maxHeight: 198)
                .clipped()
                .padding(.bottom, TrayLayout.dateBottomPadding)
        }
    }

    private func dateQuickChip(_ title: String, isSelected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            TrayHaptics.shared.selection()
            action()
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .foregroundStyle(isSelected ? theme.onAccent : Color.primary)
                .background(
                    Capsule()
                        .fill(isSelected ? Color.financeAccent : Color.financePaper)
                )
                .overlay(
                    Capsule()
                        .stroke(isSelected ? Color.financeAccent : Color.primary.opacity(0.1), lineWidth: 1)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - Account / From / To Tray

    private var accountTray: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(model.ledger.accounts) { account in
                    let selected = isAccountSelected(account.id)
                    let badge = transferOppositeBadge(for: account.id)
                    Button {
                        TrayHaptics.shared.selection()
                        onSelectAccount(account.id)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: account.kind.icon)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(selected ? Color.financeAccent : Color.secondary)
                            Text(account.name)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            if let badge {
                                Text(badge)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 62)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(selected ? Color.financeAccent.opacity(0.14) : Color.financePaper)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(selected ? Color.financeAccent : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("tray.account.\(account.name)")
                }

                Button {
                    TrayHaptics.shared.selection()
                    onAddAccount()
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.financeAccent)
                        Text("Add")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.financeAccent)
                    }
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.financeAccent.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.financeAccent.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tray.account.add")
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, TrayLayout.scrollBottomPadding)
        }
    }

    private func isAccountSelected(_ id: UUID) -> Bool {
        switch activeField {
        case .account, .from:
            purchase.accountID == id
        case .to:
            purchase.destinationAccountID == id
        default:
            false
        }
    }

    private func transferOppositeBadge(for id: UUID) -> String? {
        guard purchase.kind == .transfer else { return nil }
        switch activeField {
        case .from where purchase.destinationAccountID == id:
            return "To"
        case .to where purchase.accountID == id:
            return "From"
        default:
            return nil
        }
    }

    // MARK: - Category Tray

    private var categoryTray: some View {
        let groups = CategoryCatalog.groups(for: purchase.kind)
        let parsed = CategoryCatalog.parse(purchase.category)
        let rows = stride(from: 0, to: groups.count, by: 3).map {
            Array(groups[$0..<min($0 + 3, groups.count)])
        }

        return ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 8) {
                        ForEach(row) { group in
                            categoryParentTile(group, parsed: parsed)
                        }
                        if row.count < 3 {
                            ForEach(0..<(3 - row.count), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            }
                        }
                    }

                    if let expanded = row.first(where: { $0.name == expandedGroup && !$0.subcategories.isEmpty }) {
                        subcategoryGrid(for: expanded, parsed: parsed)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, TrayLayout.scrollBottomPadding)
        }
    }

    private func categoryParentTile(_ group: CategoryGroup, parsed: (parent: String, sub: String?)) -> some View {
        let isSelected = parsed.parent.caseInsensitiveCompare(group.name) == .orderedSame
        let isExpanded = expandedGroup == group.name
        let hasSubs = !group.subcategories.isEmpty

        return Button {
            TrayHaptics.shared.selection()
            if hasSubs {
                purchase.category = group.name
                withAnimation(.snappy(duration: 0.2)) {
                    expandedGroup = isExpanded ? nil : group.name
                }
            } else {
                purchase.category = group.name
                expandedGroup = nil
                onCategoryCommitted()
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: group.icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.financeAccent : Color.secondary)
                HStack(spacing: 2) {
                    Text(group.name)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if hasSubs {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(isExpanded ? Color.financeAccent : Color.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .padding(.horizontal, 6)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.financeAccent.opacity(0.14) : Color.financePaper)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(isSelected ? Color.financeAccent : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tray.category.\(group.name)")
    }

    private func subcategoryGrid(for group: CategoryGroup, parsed: (parent: String, sub: String?)) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(group.subcategories, id: \.self) { sub in
                let fullValue = CategoryCatalog.format(parent: group.name, sub: sub)
                let isSelected = parsed.parent.caseInsensitiveCompare(group.name) == .orderedSame
                    && parsed.sub?.caseInsensitiveCompare(sub) == .orderedSame
                Button {
                    TrayHaptics.shared.selection()
                    purchase.category = fullValue
                    withAnimation(.snappy(duration: 0.2)) {
                        expandedGroup = nil
                    }
                    onCategoryCommitted()
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: CategoryCatalog.icon(for: fullValue))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(isSelected ? Color.financeAccent : Color.secondary)
                        Text(sub)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSelected ? Color.financeAccent.opacity(0.18) : Color.financeCard)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isSelected ? Color.financeAccent : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 1)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tray.subcategory.\(sub)")
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.financeAccent.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.financeAccent.opacity(0.22), lineWidth: 1)
        )
    }

    private func syncExpandedGroup() {
        guard activeField == .category else { return }
        let parsed = CategoryCatalog.parse(purchase.category)
        if parsed.sub != nil,
           let group = CategoryCatalog.groups(for: purchase.kind)
               .first(where: { $0.name.caseInsensitiveCompare(parsed.parent) == .orderedSame }),
           !group.subcategories.isEmpty {
            expandedGroup = group.name
        }
    }
}

struct TrayHeaderBar: View {
    let title: String
    let canStepPrevious: Bool
    let canStepNext: Bool
    let identifierPrefix: String
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.leading, 4)

            Spacer()

            Button {
                TrayHaptics.shared.selection()
                onPrevious()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 38, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(canStepPrevious ? Color.primary : Color.secondary.opacity(0.35))
            .disabled(!canStepPrevious)
            .accessibilityLabel("Previous field")
            .accessibilityIdentifier("\(identifierPrefix).prev")

            Button {
                TrayHaptics.shared.selection()
                onNext()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 38, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(canStepNext ? Color.primary : Color.secondary.opacity(0.35))
            .disabled(!canStepNext)
            .accessibilityLabel("Next field")
            .accessibilityIdentifier("\(identifierPrefix).next")

            Button {
                TrayHaptics.shared.selection()
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 38, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Close tray")
            .accessibilityIdentifier("\(identifierPrefix).close")
        }
        .padding(.horizontal, 12)
        .frame(height: TrayLayout.headerHeight)
        .background(Color.financeCard)
    }
}

struct CalculatorTrayView: View {
    let title: String
    @Binding var calculator: CalculatorEngine
    let canStepPrevious: Bool
    let canStepNext: Bool
    let identifierPrefix: String
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onClose: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            TrayHeaderBar(
                title: title,
                canStepPrevious: canStepPrevious,
                canStepNext: canStepNext,
                identifierPrefix: identifierPrefix,
                onPrevious: onPrevious,
                onNext: onNext,
                onClose: onClose
            )
            Divider()
            CalculatorKeypadView(calculator: $calculator, onConfirm: onConfirm)
                .frame(height: TrayLayout.bodyHeight)
        }
        .background {
            Color.financeCard
                .ignoresSafeArea(edges: .bottom)
        }
        .onAppear {
            TrayHaptics.shared.prepare()
        }
    }
}

struct CalculatorKeypadView: View {
    @Environment(\.registryTheme) private var theme

    @Binding var calculator: CalculatorEngine
    let onConfirm: () -> Void

    private enum KeyStyle {
        case digit
        case secondary
        case accent
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                calcButton("+", label: "Add", id: "calc.key.plus", style: .secondary) {
                    calculator.press(.op(.add))
                }
                calcButton("-", label: "Subtract", id: "calc.key.minus", style: .secondary) {
                    calculator.press(.op(.subtract))
                }
                calcButton("×", label: "Multiply", id: "calc.key.mul", style: .secondary) {
                    calculator.press(.op(.multiply))
                }
                calcButton("÷", label: "Divide", id: "calc.key.div", style: .secondary) {
                    calculator.press(.op(.divide))
                }
            }
            HStack(spacing: 6) {
                calcButton("7", id: "calc.key.7", style: .digit) { calculator.press(.digit(7)) }
                calcButton("8", id: "calc.key.8", style: .digit) { calculator.press(.digit(8)) }
                calcButton("9", id: "calc.key.9", style: .digit) { calculator.press(.digit(9)) }
                calcButton("=", label: "Equals", id: "calc.key.eq", style: .secondary) {
                    calculator.press(.equals)
                }
            }
            HStack(spacing: 6) {
                calcButton("4", id: "calc.key.4", style: .digit) { calculator.press(.digit(4)) }
                calcButton("5", id: "calc.key.5", style: .digit) { calculator.press(.digit(5)) }
                calcButton("6", id: "calc.key.6", style: .digit) { calculator.press(.digit(6)) }
                calcButton(".", label: "Decimal", id: "calc.key.dot", style: .secondary) {
                    calculator.press(.decimal)
                }
            }
            HStack(spacing: 6) {
                calcButton("1", id: "calc.key.1", style: .digit) { calculator.press(.digit(1)) }
                calcButton("2", id: "calc.key.2", style: .digit) { calculator.press(.digit(2)) }
                calcButton("3", id: "calc.key.3", style: .digit) { calculator.press(.digit(3)) }
                calcButton("⌫", label: "Backspace", id: "calc.key.back", style: .secondary) {
                    calculator.press(.backspace)
                }
            }
            HStack(spacing: 6) {
                calcButton("C", label: "Clear", id: "calc.key.clear", style: .secondary) {
                    calculator.press(.clear)
                }
                calcButton("0", id: "calc.key.0", style: .digit) { calculator.press(.digit(0)) }
                calcButton("00", id: "calc.key.00", style: .digit) { calculator.press(.doubleZero) }
                calcButton("OK", label: "OK", id: "calc.key.ok", style: .accent) {
                    calculator.press(.equals)
                    onConfirm()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, TrayLayout.keypadBottomPadding)
        .onAppear {
            TrayHaptics.shared.prepare()
        }
    }

    private func calcButton(
        _ title: String,
        label: String? = nil,
        id: String,
        style: KeyStyle,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            TrayHaptics.shared.keyTap()
            action()
        } label: {
            Text(title)
                .font(style == .digit ? .title3.weight(.semibold).monospacedDigit() : .headline.weight(.semibold))
                .foregroundStyle(foreground(for: style))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(background(for: style))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(border(for: style), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? title)
        .accessibilityIdentifier(id)
    }

    private func foreground(for style: KeyStyle) -> Color {
        switch style {
        case .digit: .primary
        case .secondary: .primary
        case .accent: theme.onAccent
        }
    }

    private func background(for style: KeyStyle) -> Color {
        switch style {
        case .digit: Color.financePaper
        case .secondary: Color.primary.opacity(0.07)
        case .accent: Color.financeAccent
        }
    }

    private func border(for style: KeyStyle) -> Color {
        switch style {
        case .digit: Color.primary.opacity(0.08)
        case .secondary: Color.primary.opacity(0.05)
        case .accent: Color.financeAccent
        }
    }
}
