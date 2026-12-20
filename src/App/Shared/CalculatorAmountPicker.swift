import Domain
import Foundation
import SwiftUI

/// Reusable custom-keypad amount picker row for Forms (replaces `.decimalPad` currency fields).
/// Supports required, optional/clearable, and zero-allowed currency values.
struct CalculatorAmountRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(StyleDebugStore.self) private var styleDebug

    let title: String
    let currency: String
    @Binding var amountText: String
    var placeholder: String = "0.00"
    var allowZero: Bool = true
    var allowEmpty: Bool = true
    var maxCents: Int64 = CalculatorEngine.maxMoneyCents
    var maskWhenPrivate: Bool = false
    var prominent: Bool = false
    var identifier: String? = nil

    @State private var showingSheet = false
    @State private var calculator = CalculatorEngine()
    @State private var revealing = true

    private var parsedCents: Int64? {
        let trimmed = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return MoneyInput.parse(trimmed)
    }

    private var displayValue: String {
        let trimmed = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return placeholder
        }
        if let cents = parsedCents {
            return MoneyInput.edit(cents)
        }
        return trimmed
    }

    private var isPlaceholder: Bool {
        amountText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Button {
            TrayHaptics.shared.selection()
            let initial = parsedCents ?? 0
            calculator = CalculatorEngine(initialCents: initial, allowsZero: allowZero)
            revealing = !(maskWhenPrivate && privacy.hideBalances) || initial == 0
            showingSheet = true
        } label: {
            if prominent {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(currency)
                        .foregroundStyle(.secondary)
                    valueText
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isPlaceholder ? Color.secondary.opacity(0.6) : .primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Spacer(minLength: 4)
                    Image(systemName: "keyboard")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.financeAccent.opacity(0.75))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 8) {
                    Text(title)
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    if !isPlaceholder {
                        Text(currency)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    valueText
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(isPlaceholder ? Color.secondary.opacity(0.7) : Color.financeAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(
            isPlaceholder
                ? placeholder
                : (maskWhenPrivate && privacy.hideBalances ? "Hidden amount" : "\(currency) \(displayValue)")
        )
        .modifier(AmountOptionalIdentifierModifier(identifier: identifier))
        .sheet(isPresented: $showingSheet) {
            CalculatorAmountSheet(
                title: title,
                currency: currency,
                calculator: $calculator,
                allowZero: allowZero,
                allowEmpty: allowEmpty,
                maxCents: maxCents,
                maskWhenPrivate: maskWhenPrivate,
                revealing: $revealing,
                onClear: allowEmpty ? {
                    amountText = ""
                    showingSheet = false
                } : nil,
                onConfirm: { cents in
                    if cents == 0 && allowEmpty && !allowZero {
                        amountText = ""
                    } else if cents == 0 && allowEmpty {
                        amountText = MoneyInput.edit(0)
                    } else {
                        amountText = MoneyInput.edit(cents)
                    }
                    showingSheet = false
                },
                onCancel: {
                    showingSheet = false
                }
            )
            .presentationDetents([.height(styleDebug.trayHeight + 150)])
            .presentationDragIndicator(.hidden)
        }
    }

    @ViewBuilder
    private var valueText: some View {
        if maskWhenPrivate && privacy.hideBalances && !isPlaceholder {
            Text(privacy.mask(displayValue))
        } else {
            Text(displayValue)
        }
    }
}

struct CalculatorAmountSheet: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(StyleDebugStore.self) private var styleDebug

    let title: String
    let currency: String
    @Binding var calculator: CalculatorEngine
    let allowZero: Bool
    let allowEmpty: Bool
    let maxCents: Int64
    let maskWhenPrivate: Bool
    @Binding var revealing: Bool
    var onClear: (() -> Void)? = nil
    let onConfirm: (Int64) -> Void
    let onCancel: () -> Void

    private var evaluatedCents: Int64? {
        let raw = allowZero ? calculator.evaluatedCentsAllowingZero : calculator.evaluatedCents
        guard let cents = raw else { return nil }
        let minAllowed: Int64 = allowZero ? 0 : 1
        guard (minAllowed...maxCents).contains(cents) else { return nil }
        return cents
    }

    private var isInvalid: Bool {
        !calculator.isEmpty && evaluatedCents == nil
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Text(revealing ? "\(currency) \(calculator.displayText)" : "\(currency) ••••")
                            .font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.45)
                            .foregroundStyle(isInvalid ? Color.red : .primary)
                            .accessibilityLabel(revealing ? "\(currency) \(calculator.displayText)" : "Hidden amount")
                            .accessibilityIdentifier("calcSheet.display")
                        if maskWhenPrivate && privacy.hideBalances {
                            Button(
                                revealing ? "Hide amount" : "Show amount",
                                systemImage: revealing ? "eye.slash" : "eye"
                            ) {
                                revealing.toggle()
                            }
                            .labelStyle(.iconOnly)
                            .frame(width: 40, height: 40)
                        }
                        Spacer(minLength: 0)
                    }
                    if isInvalid, maxCents < CalculatorEngine.maxMoneyCents {
                        Text("Max \(MoneyInput.display(maxCents, currency: currency))")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider()
                CalculatorKeypadView(calculator: $calculator) {
                    if let cents = evaluatedCents {
                        onConfirm(cents)
                    } else if calculator.isEmpty && allowZero {
                        onConfirm(0)
                    } else if calculator.isEmpty && allowEmpty {
                        onClear?()
                    }
                }
                .frame(height: styleDebug.trayHeight)
                .background(Color.financeCard)
                .onChange(of: calculator.displayText) { _, _ in
                    if !revealing { revealing = true }
                }
            }
            .background(Color.financePaper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                if let onClear {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Clear", action: onClear)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("calcSheet.clear")
                    }
                }
            }
        }
        .tint(Color.financeAccent)
    }
}

private struct AmountOptionalIdentifierModifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
