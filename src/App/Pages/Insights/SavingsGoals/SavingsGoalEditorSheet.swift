import Application
import Domain
import SwiftUI

struct SavingsGoalEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let existing: SavingsGoal?
    @State private var name: String
    @State private var targetText: String
    @State private var currencyCode: String
    @State private var icon: String
    @State private var colorName: String
    @State private var hasTargetDate: Bool
    @State private var targetDate: Date
    @State private var errorMessage: String?
    @FocusState private var amountFocused: Bool

    init(goal: SavingsGoal?, defaultCurrency: String) {
        self.existing = goal
        _name = State(initialValue: goal?.name ?? "")
        _targetText = State(initialValue: goal.map { MoneyInput.edit($0.targetCents) } ?? "")
        _currencyCode = State(initialValue: goal?.currencyCode ?? defaultCurrency)
        _icon = State(initialValue: goal?.icon ?? "target")
        _colorName = State(initialValue: goal?.colorName ?? "evergreen")
        _hasTargetDate = State(initialValue: goal?.targetDate != nil)
        _targetDate = State(initialValue: goal?.targetDate ?? Calendar.current.date(byAdding: .month, value: 6, to: .now) ?? .now)
    }

    private var isEditing: Bool { existing != nil }

    private var isCurrencyLocked: Bool {
        guard let existing else { return false }
        return !existing.allocations.isEmpty || !existing.events.isEmpty
    }

    private var parsedTarget: Int64? {
        guard let cents = MoneyInput.parse(targetText), cents > 0, cents <= CalculatorEngine.maxMoneyCents else {
            return nil
        }
        return cents
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsedTarget != nil
    }

    private var availableCurrencies: [String] {
        let liquidCurrencies = Set(model.ledger.activeAccounts.filter { $0.kind.isLiquid }.map(\.currencyCode))
        let preferred = Ledger.supportedCurrencies.filter { liquidCurrencies.contains($0) }
        return preferred.isEmpty ? Ledger.supportedCurrencies : preferred + Ledger.supportedCurrencies.filter { !liquidCurrencies.contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                detailsSection
                targetSection
                appearanceSection
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle(isEditing ? "Edit savings goal" : "New savings goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("goal.editor.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(!canSave)
                        .accessibilityIdentifier("goal.editor.save")
                }
            }
            .alert("Couldn’t save goal", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }

    private var detailsSection: some View {
        Section {
            TextField("Goal name (e.g. Emergency Fund)", text: $name)
                .accessibilityIdentifier("goal.editor.name")
            if isCurrencyLocked {
                LabeledContent("Currency", value: currencyCode)
                    .accessibilityIdentifier("goal.editor.currency")
            } else {
                Picker("Currency", selection: $currencyCode) {
                    ForEach(availableCurrencies, id: \.self) { code in
                        Text(code).tag(code)
                    }
                }
                .accessibilityIdentifier("goal.editor.currency")
            }
        } footer: {
            if isCurrencyLocked {
                Text("Currency is locked after funds have been moved in or out of this goal.")
            } else {
                Text("Only liquid accounts in \(currencyCode) can fund this pot.")
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private var targetSection: some View {
        Section {
            HStack(alignment: .firstTextBaseline) {
                Text(currencyCode).foregroundStyle(.secondary)
                TextField(MoneyInput.edit(0), text: $targetText)
                    .keyboardType(.decimalPad)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .focused($amountFocused)
                    .accessibilityLabel("Target amount")
                    .accessibilityIdentifier("goal.editor.target")
                if amountFocused {
                    KeyboardDismissButton { amountFocused = false }
                }
            }
            Toggle("Target date", isOn: $hasTargetDate)
                .accessibilityIdentifier("goal.editor.targetDateToggle")
            if hasTargetDate {
                DatePicker("Date", selection: $targetDate, displayedComponents: .date)
                    .accessibilityIdentifier("goal.editor.targetDate")
            }
        } header: {
            Text("Target")
        } footer: {
            if !targetText.isEmpty && parsedTarget == nil {
                Text("Enter a positive target amount with up to two decimal places.")
                    .foregroundStyle(.red)
            } else {
                Text("You can continue topping up past your target once reached.")
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            let accent = SavingsGoalPalette.color(for: colorName)
            HStack {
                Spacer()
                PotProgressRing(progress: 0.65, icon: icon, color: accent, size: 68, lineWidth: 6)
                Spacer()
            }
            .padding(.vertical, 6)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(SavingsGoalPalette.colors) { swatch in
                    let selected = swatch.name == colorName
                    Button {
                        TrayHaptics.shared.selection()
                        colorName = swatch.name
                    } label: {
                        Circle()
                            .fill(swatch.color)
                            .frame(width: 32, height: 32)
                            .overlay {
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(SavingsGoalPalette.icons, id: \.self) { symbol in
                    let selected = symbol == icon
                    Button {
                        TrayHaptics.shared.selection()
                        icon = symbol
                    } label: {
                        Image(systemName: symbol)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(selected ? .white : accent)
                            .frame(width: 38, height: 38)
                            .background(selected ? accent : accent.opacity(0.12), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(Color.financeCard)
    }

    private func save() {
        guard let target = parsedTarget else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var draft: SavingsGoal
        if var edited = existing {
            edited.name = trimmedName
            edited.targetCents = target
            edited.currencyCode = currencyCode
            edited.icon = icon
            edited.colorName = colorName
            edited.targetDate = hasTargetDate ? targetDate : nil
            draft = edited
        } else {
            draft = SavingsGoal(
                name: trimmedName,
                icon: icon,
                colorName: colorName,
                currencyCode: currencyCode,
                targetCents: target,
                targetDate: hasTargetDate ? targetDate : nil
            )
        }
        do {
            try model.saveSavingsGoal(draft)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
