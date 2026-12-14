import Domain
import Foundation
import SwiftUI

enum TransactionEntryMode: String, CaseIterable, Identifiable {
    case native
    case tray

    var id: String { rawValue }

    var title: String {
        switch self {
        case .native: "Native"
        case .tray: "Tray"
        }
    }
}

struct ExpenseView: View {
    @Environment(AppModel.self) private var model
    let purchase: Purchase?
    var initialDate: Date = .now
    var onSaved: ((Date) -> Void)?

    var body: some View {
        if let account = model.ledger.accounts.first {
            ExpenseForm(
                purchase: purchase ?? Purchase(
                    title: "",
                    category: CategoryCatalog.groups(for: .expense).first?.name ?? "Food",
                    accountID: account.id,
                    total: 0,
                    date: initialDate
                ),
                editing: purchase != nil,
                onSaved: onSaved
            )
        }
    }
}

private struct ExpenseForm: View {
    private static let maxAmountCents: Int64 = CalculatorEngine.maxMoneyCents

    @Environment(AppModel.self) private var model
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone

    @AppStorage private var storedEntryMode: String
    @State private var purchase: Purchase
    @State private var amount: String
    @State private var calculator: CalculatorEngine
    @State private var split: SplitDraft
    @State private var activeTrayField: TransactionTrayField?
    @State private var showingSplit = false
    @State private var showingAddAccount = false
    @State private var knownAccountIDsBeforeAdd: Set<UUID> = []
    @State private var saveError: String?
    @State private var saved = false
    @State private var didInitializeFocus = false
    @FocusState private var focus: FocusField?

    private enum FocusField: Hashable {
        case amount
        case title
        case trayNote
    }

    let editing: Bool
    let onSaved: ((Date) -> Void)?

    init(purchase: Purchase, editing: Bool, onSaved: ((Date) -> Void)?) {
        if let testID = ProcessInfo.processInfo.environment["BRO_FINANCE_TEST_LEDGER"] {
            _storedEntryMode = AppStorage(
                wrappedValue: TransactionEntryMode.native.rawValue,
                "bro-finance.entryMode.\(testID)"
            )
        } else {
            _storedEntryMode = AppStorage(
                wrappedValue: TransactionEntryMode.tray.rawValue,
                "bro-finance.entryMode"
            )
        }
        _purchase = State(initialValue: purchase)
        _amount = State(initialValue: editing ? MoneyInput.edit(purchase.total) : "")
        _calculator = State(initialValue: CalculatorEngine(initialCents: editing ? purchase.total : nil))
        _split = State(initialValue: SplitDraft(purchase: purchase))
        self.editing = editing
        self.onSaved = onSaved
    }

    private var entryMode: TransactionEntryMode {
        TransactionEntryMode(rawValue: storedEntryMode) ?? .tray
    }

    private var entryModeBinding: Binding<TransactionEntryMode> {
        Binding(
            get: { entryMode },
            set: { switchEntryMode(to: $0) }
        )
    }

    private var kindBinding: Binding<Purchase.Kind> {
        Binding(
            get: { purchase.kind },
            set: { switchKind(to: $0) }
        )
    }

    private var locked: Bool { !purchase.repayments.isEmpty }

    private var traySequence: [TransactionTrayField] {
        TransactionTrayField.sequence(for: purchase.kind, locked: locked)
    }

    private var initialTrayField: TransactionTrayField {
        purchase.kind == .transfer ? .from : .account
    }

    private var entry: Purchase? {
        var copy = purchase
        if !locked {
            let parsedTotal: Int64? = switch entryMode {
            case .native: MoneyInput.parse(amount)
            case .tray: calculator.evaluatedCents
            }
            guard let total = parsedTotal, (1...Self.maxAmountCents).contains(total) else { return nil }
            copy.total = total
        }

        switch copy.kind {
        case .expense:
            copy.destinationAccountID = nil
        case .income:
            copy.destinationAccountID = nil
            copy.shares = []
            copy.splitMethod = nil
        case .transfer:
            guard let dest = copy.destinationAccountID,
                  dest != copy.accountID,
                  model.ledger.accounts.contains(where: { $0.id == dest }) else {
                return nil
            }
            copy.category = CategoryCatalog.groups(for: .transfer).first?.name ?? "Transfer"
            copy.shares = []
            copy.splitMethod = nil
        }

        if copy.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.title = copy.category
        }
        return copy
    }

    private var navigationTitleText: String {
        switch purchase.kind {
        case .expense: editing ? "Edit expense" : "Add expense"
        case .income: editing ? "Edit income" : "Add income"
        case .transfer: editing ? "Edit transfer" : "Add transfer"
        }
    }

    var body: some View {
        let candidate = entry
        let preview: Result<Purchase, any Error>? = candidate.map { bill in
            if bill.kind == .expense {
                return Result { try split.applying(to: bill) }
            }
            return .success(bill)
        }

        NavigationStack {
            VStack(spacing: 0) {
                kindSwitcher
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .background(Color.financePaper)

                switch entryMode {
                case .native:
                    nativeForm(candidate: candidate, preview: preview)
                case .tray:
                    trayForm(candidate: candidate, preview: preview)
                }
            }
            .background(Color.financePaper)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if focus != nil {
                    floatingKeyboardBar
                }
            }
            .navigationTitle(navigationTitleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("expense.cancel")
                }
                ToolbarItem(placement: .principal) {
                    Picker("Input mode", selection: entryModeBinding) {
                        ForEach(TransactionEntryMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 148)
                    .accessibilityIdentifier("expense.inputMode")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !saved, case .success(let bill) = preview else { return }
                        do {
                            try model.savePurchase(bill)
                            saved = true
                            onSaved?(bill.date)
                            dismiss()
                        } catch {
                            saveError = error.localizedDescription
                        }
                    }
                    .disabled(saved || (try? preview?.get()) == nil)
                    .accessibilityIdentifier("expense.save")
                }
            }
            .task {
                guard !didInitializeFocus else { return }
                didInitializeFocus = true
                guard !editing && !locked else { return }
                switch entryMode {
                case .native:
                    focus = .amount
                case .tray:
                    activeTrayField = initialTrayField
                }
            }
            .onChange(of: focus) { _, newFocus in
                if entryMode == .tray, newFocus == .trayNote {
                    activeTrayField = .note
                }
            }
            .sheet(isPresented: $showingSplit) {
                if let candidate, candidate.kind == .expense {
                    SplitBillSheet(purchase: candidate, split: $split)
                }
            }
            .sheet(isPresented: $showingAddAccount, onDismiss: selectNewlyAddedAccountIfNeeded) {
                AccountEditor(account: nil)
            }
            .alert("Couldn’t save transaction", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
        .withStyleDebugOverlay()
        .interactiveDismissDisabled()
    }

    // MARK: - Shared Controls

    private var kindSwitcher: some View {
        Picker("Transaction type", selection: kindBinding) {
            Text("Income").tag(Purchase.Kind.income)
            Text("Expense").tag(Purchase.Kind.expense)
            Text("Transfer").tag(Purchase.Kind.transfer)
        }
        .pickerStyle(.segmented)
        .disabled(locked)
        .accessibilityIdentifier("expense.kind")
    }

    private var floatingKeyboardBar: some View {
        let isNative = entryMode == .native
        let prevDisabled = isNative ? (focus != .title || locked) : !canStepTray(-1)
        let nextDisabled = isNative ? (focus != .amount) : !canStepTray(1)

        return HStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    if isNative {
                        focus = .amount
                    } else {
                        TrayHaptics.shared.selection()
                        stepTray(-1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 36, minHeight: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(prevDisabled ? Color.secondary.opacity(0.4) : Color.primary)
                .disabled(prevDisabled)
                .accessibilityLabel("Previous field")
                .accessibilityIdentifier("keyboard.prev")

                Button {
                    if isNative {
                        focus = .title
                    } else {
                        TrayHaptics.shared.selection()
                        stepTray(1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 36, minHeight: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(nextDisabled ? Color.secondary.opacity(0.4) : Color.primary)
                .disabled(nextDisabled)
                .accessibilityLabel("Next field")
                .accessibilityIdentifier("keyboard.next")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .glassEffect(.regular.interactive(), in: .capsule)

            Spacer()

            Button {
                if !isNative {
                    TrayHaptics.shared.selection()
                    activeTrayField = nil
                }
                focus = nil
            } label: {
                Text("Done")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 40)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityIdentifier("keyboard.done")
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, styleDebug.keyboardBarGap)
    }

    // MARK: - Mode A: Native Form

    private func nativeForm(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        Form {
            Section {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.currencyCode)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    TextField("0", text: $amount)
                        .keyboardType(.decimalPad)
                        .font(.largeTitle.bold().monospacedDigit())
                        .focused($focus, equals: .amount)
                        .accessibilityLabel("Amount in \(model.currencyCode)")
                        .accessibilityIdentifier("expense.amount")
                        .disabled(locked)
                }
                .padding(.vertical, 6)
                TextField("Title (optional)", text: $purchase.title)
                    .submitLabel(.done)
                    .onSubmit { focus = nil }
                    .focused($focus, equals: .title)
                    .accessibilityIdentifier("expense.title")
            } footer: {
                if !locked && MoneyInput.parse(amount) == nil && !amount.isEmpty {
                    Text("Enter an amount above zero with up to two decimal places.")
                } else if !locked, let parsed = MoneyInput.parse(amount), parsed <= 0 {
                    Text("Enter an amount above zero.")
                }
            }
            .listRowBackground(Color.financeCard)

            Section {
                switch purchase.kind {
                case .expense:
                    AccountPicker(title: "Paid with", selection: $purchase.accountID)
                        .accessibilityIdentifier("expense.account")
                        .disabled(locked)
                    nativeCategoryPicker
                case .income:
                    AccountPicker(title: "Received in", selection: $purchase.accountID)
                        .accessibilityIdentifier("expense.account")
                        .disabled(locked)
                    nativeCategoryPicker
                case .transfer:
                    AccountPicker(title: "From", selection: transferFromBinding)
                        .accessibilityIdentifier("expense.account")
                        .disabled(locked)
                    if model.ledger.accounts.count >= 2 {
                        AccountPicker(title: "To", selection: transferToBinding)
                            .accessibilityIdentifier("expense.destinationAccount")
                            .disabled(locked)
                    } else {
                        LabeledContent("To", value: "Add another account")
                            .foregroundStyle(.secondary)
                    }
                }
                DatePicker("Date", selection: $purchase.date, displayedComponents: .date)
                    .accessibilityIdentifier("expense.date")
                    .disabled(locked)
            } footer: {
                if locked {
                    Text(lockedFooterText)
                } else if purchase.kind == .transfer && model.ledger.accounts.count < 2 {
                    Text("Add a second account to record a transfer.")
                }
            }
            .listRowBackground(Color.financeCard)

            if purchase.kind == .expense {
                Section {
                    Button {
                        focus = nil
                        showingSplit = true
                    } label: {
                        HStack {
                            Label(split.friends.isEmpty ? "Split this bill" : "Edit split", systemImage: "person.2")
                                .foregroundStyle(candidate == nil ? .secondary : Color.financeAccent)
                            Spacer()
                            if !split.friends.isEmpty {
                                Text(split.people)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(candidate == nil)
                    .accessibilityIdentifier("expense.split")

                    if !split.friends.isEmpty {
                        switch preview {
                        case .success(let bill):
                            SplitTotals(purchase: bill, prefix: "expense")
                        case .failure(let error):
                            Text(error.localizedDescription).foregroundStyle(.red)
                        case nil:
                            EmptyView()
                        }
                    }
                }
                .listRowBackground(Color.financeCard)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .scrollDismissesKeyboard(.interactively)
    }

    private var nativeCategoryPicker: some View {
        let groups = CategoryCatalog.groups(for: purchase.kind)
        return Menu {
            ForEach(groups) { group in
                if group.subcategories.isEmpty {
                    Button {
                        purchase.category = group.name
                    } label: {
                        Label(group.name, systemImage: group.icon)
                    }
                } else {
                    Menu {
                        Button {
                            purchase.category = group.name
                        } label: {
                            Label("\(group.name) (General)", systemImage: group.icon)
                        }
                        Divider()
                        ForEach(group.subcategories, id: \.self) { sub in
                            let full = CategoryCatalog.format(parent: group.name, sub: sub)
                            Button {
                                purchase.category = full
                            } label: {
                                Label(sub, systemImage: CategoryCatalog.icon(for: full))
                            }
                        }
                    } label: {
                        Label(group.name, systemImage: group.icon)
                    }
                }
            }
        } label: {
            LabeledContent("Category") {
                HStack(spacing: 6) {
                    Image(systemName: CategoryCatalog.icon(for: purchase.category))
                        .foregroundStyle(Color.financeAccent)
                    Text(purchase.category)
                        .foregroundStyle(.primary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityIdentifier("expense.category")
    }

    // MARK: - Mode B: Tray Form

    private func trayForm(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        trayRow(
                            label: "Date",
                            field: .date,
                            identifier: "tray.field.date",
                            disabled: locked
                        ) {
                            Text(formattedTrayDate(purchase.date))
                                .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                                .foregroundStyle(locked ? .secondary : .primary)
                        }

                        if purchase.kind == .transfer {
                            trayRow(
                                label: "From",
                                field: .from,
                                identifier: "tray.field.from",
                                disabled: locked
                            ) {
                                accountValueLabel(for: purchase.accountID)
                            }
                            trayRow(
                                label: "To",
                                field: .to,
                                identifier: "tray.field.to",
                                disabled: locked
                            ) {
                                if let dest = purchase.destinationAccountID {
                                    accountValueLabel(for: dest)
                                } else {
                                    Text("Select account")
                                        .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            trayRow(
                                label: "Account",
                                field: .account,
                                identifier: "tray.field.account",
                                disabled: locked
                            ) {
                                accountValueLabel(for: purchase.accountID)
                            }
                            trayRow(
                                label: "Category",
                                field: .category,
                                identifier: "tray.field.category",
                                disabled: false
                            ) {
                                HStack(spacing: 6) {
                                    Image(systemName: CategoryCatalog.icon(for: purchase.category))
                                        .font(.system(size: styleDebug.fieldValueSize, weight: .semibold))
                                        .foregroundStyle(Color.financeAccent)
                                    Text(purchase.category)
                                        .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                            }
                        }

                        trayRow(
                            label: "Amount",
                            field: .amount,
                            identifier: "tray.field.amount",
                            disabled: locked
                        ) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(model.currencyCode)
                                    .font(.system(size: max(12, styleDebug.fieldLabelSize - 2), weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Text(locked ? MoneyInput.edit(purchase.total) : calculator.displayText)
                                    .font(.system(size: styleDebug.amountValueSize, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(amountForegroundColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                        }

                        trayNoteRow
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .registrySurface()

                    if locked {
                        Text(lockedFooterText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    } else if purchase.kind == .transfer && model.ledger.accounts.count < 2 {
                        Text("Add a second account to record a transfer.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }

                    if purchase.kind == .expense {
                        traySplitCard(candidate: candidate, preview: preview)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
            .background(Color.financePaper)

            if let field = activeTrayField, field != .note {
                TransactionInputTray(
                    activeField: field,
                    purchase: $purchase,
                    calculator: $calculator,
                    canStepPrevious: canStepTray(-1),
                    canStepNext: canStepTray(1),
                    onPrevious: { stepTray(-1) },
                    onNext: { stepTray(1) },
                    onClose: {
                        activeTrayField = nil
                        focus = nil
                    },
                    onSelectAccount: handleTrayAccountSelection,
                    onAddAccount: {
                        knownAccountIDsBeforeAdd = Set(model.ledger.accounts.map(\.id))
                        showingAddAccount = true
                    },
                    onCategoryCommitted: { stepTray(1) },
                    onAmountConfirmed: {
                        if canStepTray(1) {
                            stepTray(1)
                        } else {
                            activeTrayField = nil
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color.financePaper)
    }

    private var amountForegroundColor: Color {
        if locked { return .secondary }
        if calculator.isEmpty { return .secondary }
        return calculator.evaluatedCents == nil ? .red : .primary
    }

    private var trayLabelWidth: CGFloat {
        max(74, CGFloat(styleDebug.fieldLabelSize) * 5)
    }

    private func accountValueLabel(for accountID: UUID) -> some View {
        let account = model.ledger.accounts.first(where: { $0.id == accountID })
        return HStack(spacing: 6) {
            if let account {
                Image(systemName: account.kind.icon)
                    .font(.system(size: styleDebug.fieldValueSize, weight: .semibold))
                    .foregroundStyle(Color.financeAccent)
            }
            Text(account?.name ?? "Unknown account")
                .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                .foregroundStyle(locked ? .secondary : .primary)
                .lineLimit(1)
        }
    }

    private func trayRow<ValueContent: View>(
        label: String,
        field: TransactionTrayField,
        identifier: String,
        disabled: Bool,
        @ViewBuilder value: () -> ValueContent
    ) -> some View {
        let isActive = activeTrayField == field
        return Button {
            guard !disabled else { return }
            TrayHaptics.shared.selection()
            focus = nil
            withAnimation(.snappy(duration: 0.2)) {
                activeTrayField = field
            }
        } label: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Text(label)
                        .font(.system(size: styleDebug.fieldLabelSize, weight: .medium))
                        .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                        .lineLimit(1)
                        .frame(width: trayLabelWidth, alignment: .leading)
                    value()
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
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    private var trayNoteRow: some View {
        let isActive = activeTrayField == .note || focus == .trayNote
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Note")
                    .font(.system(size: styleDebug.fieldLabelSize, weight: .medium))
                    .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                    .lineLimit(1)
                    .frame(width: trayLabelWidth, alignment: .leading)
                TextField("Optional note", text: $purchase.title)
                    .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                    .submitLabel(.done)
                    .onSubmit {
                        focus = nil
                        activeTrayField = nil
                    }
                    .focused($focus, equals: .trayNote)
                    .accessibilityIdentifier("tray.field.note")
            }
            .frame(minHeight: styleDebug.formRowHeight)
            Rectangle()
                .fill(isActive ? Color.financeAccent : Color.clear)
                .frame(height: isActive ? 2 : 0)
        }
    }

    private func traySplitCard(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                focus = nil
                activeTrayField = nil
                showingSplit = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "person.2")
                        .font(.subheadline.weight(.semibold))
                    Text(split.friends.isEmpty ? "Split this bill" : "Edit split")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if !split.friends.isEmpty {
                        Text(split.people)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .foregroundStyle(candidate == nil ? .secondary : Color.financeAccent)
                .frame(minHeight: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(candidate == nil)
            .accessibilityIdentifier("expense.split")

            if !split.friends.isEmpty {
                Divider()
                switch preview {
                case .success(let bill):
                    SplitTotals(purchase: bill, prefix: "expense")
                        .font(.subheadline)
                case .failure(let error):
                    Text(error.localizedDescription)
                        .font(.footnote)
                        .foregroundStyle(.red)
                case nil:
                    EmptyView()
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .registrySurface()
    }

    // MARK: - State Transitions

    private var transferFromBinding: Binding<UUID> {
        Binding(
            get: { purchase.accountID },
            set: { newFrom in
                if newFrom == purchase.destinationAccountID {
                    purchase.destinationAccountID = purchase.accountID
                }
                purchase.accountID = newFrom
            }
        )
    }

    private var transferToBinding: Binding<UUID> {
        Binding(
            get: { purchase.destinationAccountID ?? purchase.accountID },
            set: { newTo in
                if newTo == purchase.accountID {
                    purchase.accountID = purchase.destinationAccountID ?? purchase.accountID
                }
                purchase.destinationAccountID = newTo
            }
        )
    }

    private func switchEntryMode(to newMode: TransactionEntryMode) {
        guard newMode != entryMode else { return }
        switch newMode {
        case .tray:
            calculator = CalculatorEngine(initialCents: MoneyInput.parse(amount))
            focus = nil
            storedEntryMode = newMode.rawValue
            if !locked {
                activeTrayField = initialTrayField
            }
        case .native:
            if let cents = calculator.evaluatedCents {
                amount = MoneyInput.edit(cents)
            } else if calculator.isEmpty {
                amount = ""
            }
            activeTrayField = nil
            focus = nil
            storedEntryMode = newMode.rawValue
            if !locked && amount.isEmpty {
                focus = .amount
            }
        }
    }

    private func switchKind(to newKind: Purchase.Kind) {
        guard !locked, newKind != purchase.kind else { return }
        purchase.kind = newKind

        // Ensure category belongs to the new kind
        let groups = CategoryCatalog.groups(for: newKind)
        let parsed = CategoryCatalog.parse(purchase.category)
        let matchesKind = groups.contains { group in
            group.name.caseInsensitiveCompare(parsed.parent) == .orderedSame
        }
        if !matchesKind {
            purchase.category = groups.first?.name ?? "Other"
        }

        // Clear split when leaving .expense
        if newKind != .expense {
            purchase.shares = []
            purchase.splitMethod = nil
            split = SplitDraft(purchase: purchase)
        }

        // Ensure valid destinationAccountID for .transfer, clear otherwise
        if newKind == .transfer {
            if purchase.destinationAccountID == nil || purchase.destinationAccountID == purchase.accountID {
                purchase.destinationAccountID = model.ledger.accounts.first(where: { $0.id != purchase.accountID })?.id
            }
        } else {
            purchase.destinationAccountID = nil
        }

        // Remap active tray field if it doesn't apply to the new kind
        if let current = activeTrayField {
            let valid = TransactionTrayField.sequence(for: newKind, locked: locked)
            if !valid.contains(current) {
                switch (current, newKind) {
                case (.account, .transfer): activeTrayField = .from
                case (.from, _), (.to, _): activeTrayField = .account
                case (.category, .transfer): activeTrayField = .amount
                default: activeTrayField = valid.first
                }
            }
        }
    }

    private func handleTrayAccountSelection(_ accountID: UUID) {
        switch activeTrayField {
        case .account:
            purchase.accountID = accountID
            stepTray(1)
        case .from:
            if accountID == purchase.destinationAccountID {
                purchase.destinationAccountID = purchase.accountID
            }
            purchase.accountID = accountID
            stepTray(1)
        case .to:
            if accountID == purchase.accountID {
                purchase.accountID = purchase.destinationAccountID ?? purchase.accountID
            }
            purchase.destinationAccountID = accountID
            stepTray(1)
        default:
            break
        }
    }

    private func selectNewlyAddedAccountIfNeeded() {
        let added = model.ledger.accounts.first { !knownAccountIDsBeforeAdd.contains($0.id) }
        guard let added else { return }
        handleTrayAccountSelection(added.id)
    }

    private func canStepTray(_ delta: Int) -> Bool {
        let seq = traySequence
        guard let current = activeTrayField,
              let index = seq.firstIndex(of: current) else { return false }
        let target = index + delta
        return seq.indices.contains(target)
    }

    private func stepTray(_ delta: Int) {
        let seq = traySequence
        guard let current = activeTrayField,
              let index = seq.firstIndex(of: current) else { return }
        let targetIndex = index + delta
        guard seq.indices.contains(targetIndex) else { return }
        let target = seq[targetIndex]
        if target == .note {
            activeTrayField = .note
            focus = .trayNote
        } else {
            focus = nil
            withAnimation(.snappy(duration: 0.2)) {
                activeTrayField = target
            }
        }
    }

    private func formattedTrayDate(_ date: Date) -> String {
        date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(weekday: .abbreviated), \(day: .twoDigits)/\(month: .twoDigits)/\(year: .padded(4))",
                locale: locale,
                timeZone: timeZone,
                calendar: calendar
            )
        )
    }

    private var lockedFooterText: String {
        let names = purchase.shares.filter { share in
            purchase.repayments.contains { $0.shareID == share.id }
        }.map(\.name).formatted()
        return "Undo repayments from \(names) to change the amount, account or date. You can still edit the title, category or split."
    }
}

struct SplitTotals: View {
    @Environment(AppModel.self) private var model
    let purchase: Purchase
    let prefix: String

    var body: some View {
        LabeledContent("Your share", value: model.money(purchase.personalShare))
            .accessibilityIdentifier("\(prefix).personal")
        LabeledContent("Owed to you", value: model.money(purchase.outstanding))
            .accessibilityIdentifier("\(prefix).owed")
    }
}
