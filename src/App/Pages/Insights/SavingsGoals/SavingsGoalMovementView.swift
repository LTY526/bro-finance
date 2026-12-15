import Application
import Domain
import SwiftUI

enum SavingsGoalMovementMode: String, CaseIterable, Sendable {
    case topUp
    case withdraw

    var title: String {
        switch self {
        case .topUp: "Top up"
        case .withdraw: "Withdraw"
        }
    }
}

private enum GoalMovementTrayField: Hashable, Sendable {
    case date
    case account
    case amount
    case note

    static let sequence: [Self] = [.date, .account, .amount, .note]

    var title: String {
        switch self {
        case .date: "Date"
        case .account: "Account"
        case .amount: "Amount"
        case .note: "Note"
        }
    }
}

struct SavingsGoalMovementView: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.registryTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    let goalID: UUID
    @Namespace private var modeAnimation
    @State private var mode: SavingsGoalMovementMode
    @State private var selectedAccountID: UUID?
    @State private var date: Date = .now
    @State private var calculator = CalculatorEngine()
    @State private var note = ""
    @State private var activeTrayField: GoalMovementTrayField? = .account
    @State private var errorMessage: String?
    @State private var saved = false
    @FocusState private var noteFocused: Bool

    init(goalID: UUID, initialMode: SavingsGoalMovementMode = .topUp) {
        self.goalID = goalID
        _mode = State(initialValue: initialMode)
    }

    private var goal: SavingsGoal? {
        model.ledger.savingsGoals.first(where: { $0.id == goalID })
    }

    private var eligibleAccounts: [Account] {
        guard let goal else { return [] }
        switch mode {
        case .topUp:
            return model.ledger.activeAccounts.filter {
                $0.kind.isLiquid && $0.currencyCode == goal.currencyCode
            }
        case .withdraw:
            let fundedIDs = Set(goal.allocations.map(\.accountID))
            return model.ledger.accounts.filter { fundedIDs.contains($0.id) }
        }
    }

    private var resolvedAccountID: UUID? {
        if let selectedAccountID, eligibleAccounts.contains(where: { $0.id == selectedAccountID }) {
            return selectedAccountID
        }
        return eligibleAccounts.first?.id
    }

    private var maxAllowedCents: Int64 {
        guard let goal, let accountID = resolvedAccountID else { return 0 }
        switch mode {
        case .topUp:
            return max(0, model.ledger.availableBalance(for: accountID))
        case .withdraw:
            return goal.reservedCents(for: accountID)
        }
    }

    private var enteredCents: Int64? {
        calculator.evaluatedCents
    }

    private var validationError: String? {
        guard let goal else { return "This goal is no longer available." }
        guard let accountID = resolvedAccountID else {
            return mode == .topUp
                ? "Add an active liquid account in \(goal.currencyCode) to top up this goal."
                : "No reserved funds available to withdraw."
        }
        guard let cents = enteredCents else { return nil }
        if cents > maxAllowedCents {
            let accName = model.accountName(accountID)
            let limitText = privacy.mask(MoneyInput.display(maxAllowedCents, currency: goal.currencyCode))
            return mode == .topUp
                ? "Exceeds available balance in \(accName) (\(limitText))."
                : "Exceeds reserved amount in \(accName) (\(limitText))."
        }
        return nil
    }

    private var canSave: Bool {
        !saved && resolvedAccountID != nil && enteredCents != nil && validationError == nil
    }

    var body: some View {
        NavigationStack {
            if let goal {
                VStack(spacing: 0) {
                    modeSwitcher(goal: goal)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                        .background(Color.financePaper)

                    movementForm(goal: goal)
                }
                .background(Color.financePaper)
                .navigationTitle(goal.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .accessibilityIdentifier("goal.movement.cancel")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { commit(goal: goal) }
                            .disabled(!canSave)
                            .accessibilityIdentifier("goal.movement.save")
                    }
                }
                .onAppear {
                    if selectedAccountID == nil {
                        selectedAccountID = eligibleAccounts.first?.id
                    }
                    if eligibleAccounts.count == 1 {
                        activeTrayField = .amount
                    }
                }
                .onChange(of: mode) { _, _ in
                    selectedAccountID = eligibleAccounts.first?.id
                }
                .onChange(of: noteFocused) { _, focused in
                    if focused { activeTrayField = .note }
                }
                .alert("Couldn’t save movement", isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(errorMessage ?? "")
                }
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }

    private func modeSwitcher(goal: SavingsGoal) -> some View {
        HStack(spacing: 0) {
            ForEach(SavingsGoalMovementMode.allCases, id: \.self) { option in
                let selected = mode == option
                let disabled = option == .withdraw && goal.savedCents == 0
                Button {
                    guard !disabled else { return }
                    TrayHaptics.shared.selection()
                    withAnimation(.snappy(duration: 0.25)) { mode = option }
                } label: {
                    Text(option.title)
                        .font(.subheadline.bold())
                        .foregroundStyle(selected ? theme.onAccent : (disabled ? Color.secondary.opacity(0.45) : Color.primary))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if selected {
                                Capsule().fill(Color.financeAccent)
                                    .matchedGeometryEffect(id: "goalMode", in: modeAnimation)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(disabled)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.financeCard, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("goal.movement.mode")
    }

    private func movementForm(goal: SavingsGoal) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        trayRow(label: "Date", field: .date, id: "goal.movement.date") {
                            Text(formattedTrayDate(date))
                                .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        trayRow(label: mode == .topUp ? "From" : "To", field: .account, id: "goal.movement.account") {
                            accountValueLabel(goal: goal)
                        }
                        trayRow(label: "Amount", field: .amount, id: "goal.movement.amount") {
                            Text("\(goal.currencyCode) \(calculator.displayText)")
                                .font(.system(size: styleDebug.amountValueSize, weight: .semibold).monospacedDigit())
                                .foregroundStyle(amountForegroundColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        noteRow
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .registrySurface()

                    quickFillBar(goal: goal)

                    if let validationError {
                        Text(validationError)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 4)
                    } else if let accountID = resolvedAccountID {
                        let limitLabel = mode == .topUp ? "Available in \(model.accountName(accountID))" : "Reserved in \(model.accountName(accountID))"
                        HStack {
                            Text(limitLabel)
                                .foregroundStyle(.secondary)
                            Spacer()
                            privacy.amountText(MoneyInput.display(maxAllowedCents, currency: goal.currencyCode))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        .font(.footnote)
                        .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
            .background(Color.financePaper)

            if let field = activeTrayField, field != .note {
                activeTray(for: field, goal: goal)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }

    @ViewBuilder
    private func quickFillBar(goal: SavingsGoal) -> some View {
        if maxAllowedCents > 0 {
            HStack(spacing: 8) {
                if mode == .topUp, goal.remainingCents > 0 {
                    let fillRemaining = min(goal.remainingCents, maxAllowedCents)
                    quickChip("Fill remaining (\(privacy.mask(MoneyInput.display(fillRemaining, currency: goal.currencyCode))))") {
                        calculator = CalculatorEngine(initialCents: fillRemaining)
                    }
                }
                quickChip(mode == .topUp ? "Max available" : "Withdraw all") {
                    calculator = CalculatorEngine(initialCents: maxAllowedCents)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            TrayHaptics.shared.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.financeAccent)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.financeAccent.opacity(0.11), in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func accountValueLabel(goal: SavingsGoal) -> some View {
        Group {
            if let accountID = resolvedAccountID,
               let account = model.ledger.accounts.first(where: { $0.id == accountID }) {
                HStack(spacing: 6) {
                    Image(systemName: account.kind.icon)
                        .font(.system(size: styleDebug.fieldValueSize, weight: .semibold))
                        .foregroundStyle(Color.financeAccent)
                    Text(account.name)
                        .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                        .lineLimit(1)
                }
            } else {
                Text("No eligible \(goal.currencyCode) account")
                    .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var trayLabelWidth: CGFloat {
        max(74, CGFloat(styleDebug.fieldLabelSize) * 5)
    }

    private var amountForegroundColor: Color {
        if calculator.isEmpty { return .secondary }
        if validationError != nil || calculator.evaluatedCents == nil { return .red }
        return .primary
    }

    private func trayRow<Content: View>(
        label: String,
        field: GoalMovementTrayField,
        id: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let isActive = activeTrayField == field
        return Button {
            TrayHaptics.shared.selection()
            noteFocused = false
            withAnimation(.snappy(duration: 0.2)) {
                activeTrayField = field
            }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(label)
                        .font(.system(size: styleDebug.fieldLabelSize, weight: .medium))
                        .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                        .frame(width: trayLabelWidth, alignment: .leading)
                    content()
                    Spacer(minLength: 0)
                }
                .frame(minHeight: styleDebug.formRowHeight)
                Rectangle()
                    .fill(isActive ? Color.financeAccent : Color.primary.opacity(0.1))
                    .frame(height: isActive ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var noteRow: some View {
        let isActive = activeTrayField == .note || noteFocused
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Note")
                    .font(.system(size: styleDebug.fieldLabelSize, weight: .medium))
                    .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                    .frame(width: trayLabelWidth, alignment: .leading)
                TextField("Optional note", text: $note)
                    .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                    .submitLabel(.done)
                    .onSubmit {
                        noteFocused = false
                        activeTrayField = nil
                    }
                    .focused($noteFocused)
                    .accessibilityIdentifier("goal.movement.note")
            }
            .frame(minHeight: styleDebug.formRowHeight)
            Rectangle()
                .fill(isActive ? Color.financeAccent : Color.clear)
                .frame(height: isActive ? 2 : 0)
        }
    }

    @ViewBuilder
    private func activeTray(for field: GoalMovementTrayField, goal: SavingsGoal) -> some View {
        switch field {
        case .date:
            VStack(spacing: 0) {
                Divider()
                TrayHeaderBar(
                    title: field.title,
                    canStepPrevious: canStep(-1),
                    canStepNext: canStep(1),
                    identifierPrefix: "goal.tray",
                    onPrevious: { step(-1) },
                    onNext: { step(1) },
                    onClose: closeTray
                )
                Divider()
                dateTrayBody
                    .frame(height: styleDebug.trayHeight)
            }
            .background { Color.financeCard.ignoresSafeArea(edges: .bottom) }
        case .account:
            VStack(spacing: 0) {
                Divider()
                TrayHeaderBar(
                    title: mode == .topUp ? "Funding account (\(goal.currencyCode))" : "Withdraw to (\(goal.currencyCode))",
                    canStepPrevious: canStep(-1),
                    canStepNext: canStep(1),
                    identifierPrefix: "goal.tray",
                    onPrevious: { step(-1) },
                    onNext: { step(1) },
                    onClose: closeTray
                )
                Divider()
                accountTrayBody(goal: goal)
                    .frame(height: styleDebug.trayHeight)
            }
            .background { Color.financeCard.ignoresSafeArea(edges: .bottom) }
        case .amount:
            CalculatorTrayView(
                title: field.title,
                calculator: $calculator,
                canStepPrevious: canStep(-1),
                canStepNext: canStep(1),
                identifierPrefix: "goal.tray",
                onPrevious: { step(-1) },
                onNext: { step(1) },
                onClose: closeTray,
                onConfirm: {
                    if canStep(1) { step(1) } else { closeTray() }
                }
            )
        case .note:
            EmptyView()
        }
    }

    private var dateTrayBody: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                dateChip("Today", selected: calendar.isDateInToday(date)) { date = .now }
                dateChip("Yesterday", selected: calendar.isDateInYesterday(date)) {
                    if let y = calendar.date(byAdding: .day, value: -1, to: .now) { date = y }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            DatePicker("Date", selection: $date, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity, maxHeight: max(120, styleDebug.trayHeight - 54 - styleDebug.trayBottomPadding))
                .clipped()
                .padding(.bottom, styleDebug.trayBottomPadding)
        }
    }

    private func dateChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            TrayHaptics.shared.selection()
            action()
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .foregroundStyle(selected ? theme.onAccent : Color.primary)
                .background(Capsule().fill(selected ? Color.financeAccent : Color.financePaper))
                .overlay(Capsule().stroke(selected ? Color.financeAccent : Color.primary.opacity(0.1), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func accountTrayBody(goal: SavingsGoal) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return ScrollView {
            if eligibleAccounts.isEmpty {
                ContentUnavailableView(
                    "No eligible accounts",
                    systemImage: "building.columns",
                    description: Text(mode == .topUp
                        ? "Create an active liquid account in \(goal.currencyCode)."
                        : "This goal has no reserved funds to withdraw.")
                )
                .padding(.top, 20)
            } else {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(eligibleAccounts) { account in
                        let selected = resolvedAccountID == account.id
                        let cents = mode == .topUp
                            ? max(0, model.ledger.availableBalance(for: account.id))
                            : goal.reservedCents(for: account.id)
                        Button {
                            TrayHaptics.shared.selection()
                            selectedAccountID = account.id
                            step(1)
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: account.kind.icon)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(selected ? Color.financeAccent : Color.secondary)
                                Text(account.name)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                privacy.amountText(MoneyInput.display(cents, currency: account.currencyCode))
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity, minHeight: 66)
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
                        .accessibilityIdentifier("goal.movement.account.\(account.name)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)
                .padding(.bottom, styleDebug.trayBottomPadding)
            }
        }
    }

    private func closeTray() {
        activeTrayField = nil
        noteFocused = false
    }

    private func canStep(_ delta: Int) -> Bool {
        guard let current = activeTrayField,
              let index = GoalMovementTrayField.sequence.firstIndex(of: current) else { return false }
        return GoalMovementTrayField.sequence.indices.contains(index + delta)
    }

    private func step(_ delta: Int) {
        guard let current = activeTrayField,
              let index = GoalMovementTrayField.sequence.firstIndex(of: current) else { return }
        let nextIndex = index + delta
        guard GoalMovementTrayField.sequence.indices.contains(nextIndex) else { return }
        let target = GoalMovementTrayField.sequence[nextIndex]
        if target == .note {
            activeTrayField = .note
            noteFocused = true
        } else {
            noteFocused = false
            withAnimation(.snappy(duration: 0.2)) {
                activeTrayField = target
            }
        }
    }

    private func formattedTrayDate(_ value: Date) -> String {
        value.formatted(
            Date.VerbatimFormatStyle(
                format: "\(weekday: .abbreviated), \(day: .twoDigits)/\(month: .twoDigits)/\(year: .padded(4))",
                locale: locale,
                timeZone: timeZone,
                calendar: calendar
            )
        )
    }

    private func commit(goal: SavingsGoal) {
        guard !saved, let accountID = resolvedAccountID, let amount = enteredCents else { return }
        do {
            switch mode {
            case .topUp:
                try model.topUpSavingsGoal(goalID: goal.id, accountID: accountID, amount: amount, date: date, note: note)
            case .withdraw:
                try model.withdrawFromSavingsGoal(goalID: goal.id, accountID: accountID, amount: amount, date: date, note: note)
            }
            saved = true
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
