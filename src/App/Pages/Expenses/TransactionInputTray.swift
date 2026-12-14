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
}

enum TransactionTrayField: Hashable, Sendable {
    case date
    case account
    case from
    case to
    case category
    case amount
    case conversion
    case note

    var title: String {
        switch self {
        case .date: "Date"
        case .account: "Account"
        case .from: "From"
        case .to: "To"
        case .category: "Category"
        case .amount: "Amount"
        case .conversion: "FX Conversion"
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
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.calendar) private var calendar
    @Environment(\.registryTheme) private var theme

    let activeField: TransactionTrayField
    @Binding var purchase: Purchase
    @Binding var calculator: CalculatorEngine
    @Binding var conversion: FXConversion
    let selectedCurrency: String
    let targetCurrency: String
    let defaultRate: Double
    let onCurrency: (String) -> Void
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
    @State private var managingCategories = false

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
                onClose: onClose,
                onEditCategories: activeField == .category ? { managingCategories = true } : nil
            )
            Divider()
            trayBody
                .frame(height: styleDebug.trayHeight)
        }
        .background {
            Color.financeCard
                .ignoresSafeArea(edges: .bottom)
        }
        .sheet(isPresented: $managingCategories, onDismiss: {
            expandedGroup = nil
            syncExpandedGroup()
        }) {
            NavigationStack {
                CategoryManagerView(kind: purchase.kind) { change in
                    change.syncDraft(&purchase)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { managingCategories = false }
                            .accessibilityIdentifier("categories.done")
                    }
                }
            }
            .interactiveDismissDisabled()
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
            VStack(spacing: 0) {
                if purchase.kind != .transfer { currencyStrip }
                CalculatorKeypadView(calculator: $calculator, onConfirm: onAmountConfirmed)
            }
        case .conversion:
            FXEditor(conversion: $conversion, source: calculator.evaluatedCents ?? 0,
                     currency: targetCurrency, defaultRate: defaultRate, onConfirm: onClose)
        case .note:
            EmptyView()
        }
    }

    private var currencyStrip: some View {
        let preferred = [targetCurrency, "SGD", "USD", "EUR", "GBP", "CNY", "JPY", "AUD", "THB"]
        let codes = (preferred + Ledger.supportedCurrencies).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(codes, id: \.self) { code in
                    let selected = code == selectedCurrency
                    Button {
                        TrayHaptics.shared.selection()
                        onCurrency(code)
                    } label: {
                        Text(code).font(.subheadline.bold())
                            .foregroundStyle(selected ? theme.onAccent : Color.primary)
                            .padding(.horizontal, 12).frame(height: 32)
                            .background(selected ? Color.financeAccent : Color.financePaper, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("fx.currency.\(code)")
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.top, 6)
        .fixedSize(horizontal: false, vertical: true)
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
                .frame(maxWidth: .infinity, maxHeight: max(120, styleDebug.trayHeight - 54 - styleDebug.trayBottomPadding))
                .clipped()
                .padding(.bottom, styleDebug.trayBottomPadding)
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
                ForEach(model.ledger.activeAccounts) { account in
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
            .padding(.bottom, styleDebug.trayBottomPadding)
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
        let groups = CategoryCatalog.groups(for: purchase.kind, in: model.ledger)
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
            .padding(.bottom, styleDebug.trayBottomPadding)
        }
    }

    private func categoryParentTile(_ group: CategoryGroupDefinition, parsed: (parent: String, sub: String?)) -> some View {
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

    private func subcategoryGrid(for group: CategoryGroupDefinition, parsed: (parent: String, sub: String?)) -> some View {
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
                        Image(systemName: CategoryCatalog.icon(for: fullValue, in: model.ledger, kind: purchase.kind))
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
           let group = CategoryCatalog.groups(for: purchase.kind, in: model.ledger)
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
    var onEditCategories: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .padding(.leading, 4)

            if let onEditCategories {
                Button(action: onEditCategories) {
                    Image(systemName: "pencil").frame(width: 34, height: 34)
                }
                .accessibilityLabel("Edit categories")
                .accessibilityIdentifier("tray.category.edit")
            }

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
    @Environment(StyleDebugStore.self) private var styleDebug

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
                .frame(height: styleDebug.trayHeight)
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

private struct FXEditor: View {
    @Binding var conversion: FXConversion
    let source: Int64
    let currency: String
    let defaultRate: Double
    let onConfirm: () -> Void

    @State private var editingRate = false
    @State private var amount = CalculatorEngine()
    @State private var rateInput = FXRateInput()

    private var converted: Int64 { conversion.converted(source) ?? 0 }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(spacing: 0) {
                    field("Converted Amount", value: "\(currency) \(MoneyInput.edit(converted))", rate: false)
                    field("Exchange Rate", value: rateInput.text ?? RateFormat.edit(conversion.rate), rate: true)
                }
                Button {
                    TrayHaptics.shared.selection()
                    conversion.setRate(defaultRate)
                    prepareInput()
                } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Reset rate")
                .accessibilityIdentifier("fx.rate.reset")
            }
            .padding(.horizontal, 10)
            CalculatorKeypadView(calculator: $amount, onConfirm: onConfirm, fxKey: press)
        }
        .onAppear { prepareInput() }
    }

    private func field(_ title: String, value: String, rate: Bool) -> some View {
        Button {
            TrayHaptics.shared.selection()
            editingRate = rate
            prepareInput()
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(value).bold().monospacedDigit()
            }
            .font(.subheadline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(editingRate == rate ? Color.financeAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(editingRate == rate ? .isSelected : [])
        .accessibilityIdentifier(rate ? "fx.field.rate" : "fx.field.converted")
    }

    private func prepareInput() {
        amount = CalculatorEngine(initialCents: converted)
        rateInput = FXRateInput()
    }

    private func press(_ key: CalculatorEngine.Key) {
        if editingRate {
            let rate = rateInput.press(key, currentRate: conversion.rate)
            conversion.setRate(rate)
        } else if source > 0, key != .decimal {
            amount.press(key)
            conversion.setConverted(amount.evaluatedCents ?? 0, for: source)
        }
    }
}

struct CalculatorKeypadView: View {
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.registryTheme) private var theme

    @Binding var calculator: CalculatorEngine
    let onConfirm: () -> Void

    var fxKey: ((CalculatorEngine.Key) -> Void)?

    private func press(_ key: CalculatorEngine.Key) {
        if let fxKey { fxKey(key) } else { calculator.press(key) }
    }

    private enum KeyStyle {
        case digit
        case secondary
        case accent
    }

    var body: some View {
        VStack(spacing: 6) {
            if fxKey == nil {
                HStack(spacing: 6) {
                    calcButton("+", label: "Add", id: "calc.key.plus", style: .secondary) {
                        press(.op(.add))
                    }
                    calcButton("-", label: "Subtract", id: "calc.key.minus", style: .secondary) {
                        press(.op(.subtract))
                    }
                    calcButton("×", label: "Multiply", id: "calc.key.mul", style: .secondary) {
                        press(.op(.multiply))
                    }
                    calcButton("÷", label: "Divide", id: "calc.key.div", style: .secondary) {
                        press(.op(.divide))
                    }
                }
            }
            HStack(spacing: 6) {
                calcButton("7", id: "calc.key.7", style: .digit) { press(.digit(7)) }
                calcButton("8", id: "calc.key.8", style: .digit) { press(.digit(8)) }
                calcButton("9", id: "calc.key.9", style: .digit) { press(.digit(9)) }
                if fxKey != nil {
                    calcButton("C", label: "Clear", id: "calc.key.clear", style: .secondary) { press(.clear) }
                } else {
                    calcButton("=", label: "Equals", id: "calc.key.eq", style: .secondary) { press(.equals) }
                }
            }
            HStack(spacing: 6) {
                calcButton("4", id: "calc.key.4", style: .digit) { press(.digit(4)) }
                calcButton("5", id: "calc.key.5", style: .digit) { press(.digit(5)) }
                calcButton("6", id: "calc.key.6", style: .digit) { press(.digit(6)) }
                calcButton(".", label: "Decimal", id: "calc.key.dot", style: .secondary) {
                    press(.decimal)
                }
            }
            HStack(spacing: 6) {
                calcButton("1", id: "calc.key.1", style: .digit) { press(.digit(1)) }
                calcButton("2", id: "calc.key.2", style: .digit) { press(.digit(2)) }
                calcButton("3", id: "calc.key.3", style: .digit) { press(.digit(3)) }
                calcButton("⌫", label: "Backspace", id: "calc.key.back", style: .secondary) {
                    press(.backspace)
                }
            }
            HStack(spacing: 6) {
                if fxKey == nil {
                    calcButton("C", label: "Clear", id: "calc.key.clear", style: .secondary) { press(.clear) }
                }
                calcButton("0", id: "calc.key.0", style: .digit) { press(.digit(0)) }
                calcButton("00", id: "calc.key.00", style: .digit) { press(.doubleZero) }
                calcButton("OK", label: "OK", id: "calc.key.ok", style: .accent) {
                    if fxKey == nil { press(.equals) }
                    onConfirm()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, styleDebug.trayBottomPadding)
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
