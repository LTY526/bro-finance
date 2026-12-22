import Application
import Domain
import Foundation
import SwiftUI

struct ExpenseView: View {
    @Environment(AppModel.self) private var model
    let purchase: Purchase?
    var initialDate: Date = .now
    var initialAccountID: UUID? = nil
    var prefill: ShortcutAddTransactionPayload? = nil
    var onSaved: ((Date) -> Void)?

    private var initialAccount: Account? {
        if let initialAccountID,
           let match = model.ledger.activeAccounts.first(where: { $0.id == initialAccountID }) {
            return match
        }
        if let prefillID = prefill?.accountID,
           let match = model.ledger.activeAccounts.first(where: { $0.id == prefillID }) {
            return match
        }
        if prefill != nil,
           let defaultID = model.ledger.defaultShortcutAccountID,
           let match = model.ledger.activeAccounts.first(where: { $0.id == defaultID }) {
            return match
        }
        return model.ledger.activeAccounts.first
    }

    private var hasPrefilledAccount: Bool {
        guard let prefill else { return false }
        if let prefillID = prefill.accountID,
           model.ledger.activeAccounts.contains(where: { $0.id == prefillID }) {
            return true
        }
        if let defaultID = model.ledger.defaultShortcutAccountID,
           model.ledger.activeAccounts.contains(where: { $0.id == defaultID }) {
            return true
        }
        return false
    }

    var body: some View {
        if let account = initialAccount {
            ExpenseForm(
                purchase: purchase ?? Purchase(
                    title: prefill?.note ?? "",
                    category: CategoryCatalog.groups(for: .expense, in: model.ledger).first?.name ?? "Food",
                    accountID: account.id,
                    total: prefill?.amountCents ?? 0,
                    date: initialDate
                ),
                editing: purchase != nil,
                initialFieldOverride: purchase == nil && hasPrefilledAccount ? .category : nil,
                ledger: model.ledger,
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

    @Namespace private var kindAnimation
    @Environment(\.registryTheme) private var theme
    @State private var foreignCurrency: String?
    @State private var conversion: FXConversion
    @State private var purchase: Purchase
    @State private var receiptTracker: ReceiptEditTracker
    @State private var isImportingReceipts = false
    @State private var cancelled = false
    @State private var calculator: CalculatorEngine
    @State private var split: SplitDraft
    @State private var activeTrayField: TransactionTrayField?
    @State private var showingSplit = false
    @State private var scheduling: Purchase?
    @State private var createdSchedule = false
    private struct PendingOverspend: Identifiable {
        let id = UUID()
        let purchase: Purchase
        let shortfalls: [OverspendAccountShortfall]
    }

    @State private var showingAddAccount = false
    @State private var knownAccountIDsBeforeAdd: Set<UUID> = []
    @State private var pendingOverspend: PendingOverspend?
    @State private var saveError: String?
    @State private var saved = false
    @State private var didInitializeFocus = false
    @State private var titleTracksCategory: Bool
    @State private var tagInput = ""
    @State private var showingTagsEditor = false
    @State private var previewingReceipt: ReceiptAttachment?
    @FocusState private var tagsFocused: Bool
    @FocusState private var noteFocused: Bool

    let editing: Bool
    let initialFieldOverride: TransactionTrayField?
    let onSaved: ((Date) -> Void)?

    init(
        purchase: Purchase,
        editing: Bool,
        initialFieldOverride: TransactionTrayField? = nil,
        ledger: Ledger,
        onSaved: ((Date) -> Void)?
    ) {
        let source = purchase.originalTotal ?? purchase.total
        let account = ledger.currency(for: purchase.accountID)
        let target = purchase.destinationAccountID.map { ledger.currency(for: $0) } ?? account
        let credited = purchase.kind == .transfer ? purchase.destinationTotal : purchase.total
        _purchase = State(initialValue: purchase)
        _titleTracksCategory = State(
            initialValue: editing
                && purchase.kind != .transfer
                && purchase.isUncategorized
                && Purchase.isUncategorizedCategory(purchase.title)
        )
        _receiptTracker = State(initialValue: ReceiptEditTracker(initial: purchase.receipts))
        _foreignCurrency = State(initialValue: purchase.originalCurrency)
        _calculator = State(initialValue: CalculatorEngine(initialCents: source))
        _conversion = State(initialValue: FXConversion(
            rate: purchase.exchangeRate ?? ledger.rate(from: purchase.originalCurrency ?? account, to: target),
            original: source, credited: credited
        ))
        _split = State(initialValue: SplitDraft(purchase: purchase))
        self.editing = editing
        self.initialFieldOverride = initialFieldOverride
        self.onSaved = onSaved
    }

    private var accountCurrency: String { model.accountCurrency(purchase.accountID) }
    private var selectedCurrency: String { foreignCurrency ?? accountCurrency }
    private var targetCurrency: String {
        purchase.destinationAccountID.map(model.accountCurrency) ?? accountCurrency
    }
    private var defaultRate: Double { model.ledger.rate(from: selectedCurrency, to: targetCurrency) }
    private var hasFX: Bool { selectedCurrency != targetCurrency }

    private func selectCurrency(_ code: String) {
        guard code != selectedCurrency else { return }
        foreignCurrency = code == accountCurrency ? nil : code
        conversion.setRate(defaultRate)
    }

    private var locked: Bool { !purchase.repayments.isEmpty }

    private var traySequence: [TransactionTrayField] {
        if styleDebug.isNativeTransactionUI {
            return TransactionTrayField.nativeSequence(for: purchase.kind, locked: locked)
        }
        return TransactionTrayField.sequence(for: purchase.kind, locked: locked)
    }

    private var initialTrayField: TransactionTrayField {
        if let initialFieldOverride { return initialFieldOverride }
        if styleDebug.isNativeTransactionUI { return .amount }
        return purchase.kind == .transfer ? .from : .account
    }

    private var entry: Purchase? {
        var copy = purchase
        copy.receipts = receiptTracker.attachments
        copy.tags = Purchase.normalizeTags(copy.tags + [tagInput])
        if !locked {
            guard let total = calculator.evaluatedCents, (1...Self.maxAmountCents).contains(total) else { return nil }
            copy.total = total
            copy.originalCurrency = nil
            copy.originalTotal = nil
            copy.destinationTotal = nil
            copy.exchangeRate = nil
            if hasFX {
                guard let converted = conversion.converted(total) else { return nil }
                copy.exchangeRate = conversion.rate
                if copy.kind == .transfer {
                    copy.destinationTotal = converted
                } else {
                    copy.originalCurrency = selectedCurrency
                    copy.originalTotal = total
                    copy.total = converted
                }
            }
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
            copy.category = CategoryCatalog.groups(for: .transfer, in: model.ledger).first?.name ?? "Transfer"
            copy.shares = []
            copy.splitMethod = nil
        }

        if copy.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.title = copy.category
        }
        return copy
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

                if styleDebug.isNativeTransactionUI {
                    nativeProtoForm(candidate: candidate, preview: preview)
                } else {
                    trayForm(candidate: candidate, preview: preview)
                }
            }
            .background(Color.financePaper)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if noteFocused {
                    floatingKeyboardBar
                }
            }
            .navigationTitle(editing ? "Edit transaction" : "Add transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        cancelled = true
                        receiptTracker.cancelEdit(using: ReceiptFileStore.shared)
                        dismiss()
                    }
                    .accessibilityIdentifier("expense.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !saved, !isImportingReceipts, case .success(let bill) = preview else { return }
                        let shortfalls = model.ledger.overspendShortfalls(saving: bill)
                        if !shortfalls.isEmpty {
                            noteFocused = false
                            tagsFocused = false
                            activeTrayField = nil
                            pendingOverspend = PendingOverspend(purchase: bill, shortfalls: shortfalls)
                            return
                        }
                        do {
                            try model.savePurchase(bill)
                            receiptTracker.commitSave(using: ReceiptFileStore.shared)
                            saved = true
                            onSaved?(bill.date)
                            dismiss()
                        } catch {
                            saveError = error.localizedDescription
                        }
                    }
                    .disabled(saved || isImportingReceipts || (try? preview?.get()) == nil)
                    .accessibilityIdentifier("expense.save")
                }
            }
            .task {
                guard !didInitializeFocus else { return }
                didInitializeFocus = true
                if editing {
                    if purchase.kind != .transfer && purchase.isUncategorized {
                        activeTrayField = .category
                    }
                    return
                }
                guard !locked else { return }
                activeTrayField = initialTrayField
            }
            .onChange(of: purchase.category) { oldCategory, newCategory in
                guard titleTracksCategory else { return }
                if purchase.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    .caseInsensitiveCompare(oldCategory) == .orderedSame {
                    purchase.title = newCategory
                } else {
                    titleTracksCategory = false
                }
            }
            .onChange(of: noteFocused) { _, focused in
                if focused {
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
            .sheet(item: $previewingReceipt) { attachment in
                ReceiptPreviewSheet(
                    attachment: attachment,
                    onUnlinkMissing: {
                        receiptTracker.remove(id: attachment.id)
                        purchase.receipts = receiptTracker.attachments
                    }
                )
            }
            .sheet(item: $scheduling, onDismiss: {
                if createdSchedule && !editing {
                    cancelled = true
                    receiptTracker.cancelEdit(using: ReceiptFileStore.shared)
                    dismiss()
                }
            }) { draft in
                let day = calendar.component(.day, from: draft.date)
                let firstDue = editing ? RecurringSchedule.nextDate(
                    after: draft.date, cadence: .monthly, anchorDay: day, calendar: calendar
                ) : draft.date
                let scheduleCategory = ScheduleEditorSheet.sanitizedCategory(
                    draft.category, kind: draft.kind, in: model.ledger
                )
                let scheduleTitle = Purchase.isUncategorizedCategory(draft.title) ? scheduleCategory : draft.title
                let schedule = RecurringSchedule(
                    kind: draft.kind, title: scheduleTitle, category: scheduleCategory, accountID: draft.accountID,
                    destinationAccountID: draft.destinationAccountID, amount: draft.total,
                    destinationAmount: draft.destinationTotal, anchorDay: day, nextDueDate: firstDue
                )
                ScheduleEditorSheet(schedule: schedule, transaction: draft, existingTransaction: editing) {
                    createdSchedule = true
                }
            }
            .sheet(item: $pendingOverspend) { pending in
                OverspendPotReleaseSheet(
                    shortfalls: pending.shortfalls,
                    transactionTitle: pending.purchase.title
                ) { releases in
                    try model.releaseReservesAndSavePurchase(
                        pending.purchase,
                        releases: releases,
                        date: .now
                    )
                    receiptTracker.commitSave(using: ReceiptFileStore.shared)
                    saved = true
                    onSaved?(pending.purchase.date)
                    dismiss()
                }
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
        .onDisappear {
            if !saved && !cancelled {
                cancelled = true
                receiptTracker.cancelEdit(using: ReceiptFileStore.shared)
            }
        }
    }

    // MARK: - Shared Controls

    @ViewBuilder
    private var kindSwitcher: some View {
        if styleDebug.isNativeTransactionUI {
            Picker("Transaction type", selection: Binding(
                get: { purchase.kind },
                set: { newKind in
                    TrayHaptics.shared.selection()
                    withAnimation(.snappy(duration: 0.22)) { switchKind(to: newKind) }
                }
            )) {
                ForEach([Purchase.Kind.income, .expense, .transfer], id: \.self) { kind in
                    Text(kind.rawValue.capitalized).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .disabled(locked)
            .accessibilityIdentifier("expense.kind")
        } else {
            HStack(spacing: 0) {
                ForEach([Purchase.Kind.income, .expense, .transfer], id: \.self) { kind in
                    let selected = purchase.kind == kind
                    Button {
                        TrayHaptics.shared.selection()
                        withAnimation(.snappy(duration: 0.25)) { switchKind(to: kind) }
                    } label: {
                        Text(kind.rawValue.capitalized)
                            .font(.subheadline.bold())
                            .foregroundStyle(selected ? theme.onAccent : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background {
                                if selected {
                                    Capsule().fill(Color.financeAccent)
                                        .matchedGeometryEffect(id: "kind", in: kindAnimation)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Color.financeCard, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.08)))
            .accessibilityElement(children: .contain)
            .disabled(locked)
            .accessibilityIdentifier("expense.kind")
        }
    }

    private var floatingKeyboardBar: some View {
        let prevDisabled = !canStepTray(-1)
        let nextDisabled = !canStepTray(1)

        return HStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    TrayHaptics.shared.selection()
                    stepTray(-1)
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
                    TrayHaptics.shared.selection()
                    stepTray(1)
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
                TrayHaptics.shared.selection()
                activeTrayField = nil
                noteFocused = false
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

    // MARK: - Native Prototype Form (Variant A: Hero Amount + Inset Rows + Optional Chips)

    private func nativeProtoForm(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        nativeHeroAmountBlock
                            .id(TransactionTrayField.amount)

                        nativeInsetFieldsCard

                        nativeOptionalChipStrip(candidate: candidate, preview: preview)

                        if showingTagsEditor || tagsFocused || !purchase.tags.isEmpty {
                            nativeTagsCard
                                .id("native.tags")
                        }

                        if locked {
                            Text(lockedFooterText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                        } else if purchase.kind == .transfer && purchase.destinationAccountID == nil && model.ledger.activeAccounts.count < 2 {
                            Text("Add a second account to record a transfer.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                        }

                        if purchase.kind == .expense && !split.friends.isEmpty {
                            nativeSplitSummaryCard(candidate: candidate, preview: preview)
                        }

                        if !receiptTracker.attachments.isEmpty {
                            nativeReceiptsThumbnailsCard
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.hidden)
                .background(Color.financePaper)
                .onChange(of: activeTrayField) { _, field in
                    guard let field else { return }
                    let target = field == .conversion ? .amount : field
                    withAnimation(.snappy(duration: 0.22)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                }
                .onChange(of: tagsFocused) { _, focused in
                    guard focused else { return }
                    withAnimation(.snappy(duration: 0.22)) {
                        proxy.scrollTo("native.tags", anchor: .center)
                    }
                }
            }

            if let field = activeTrayField, field != .note {
                TransactionInputTray(
                    activeField: field,
                    purchase: $purchase,
                    calculator: $calculator,
                    conversion: $conversion,
                    selectedCurrency: selectedCurrency,
                    targetCurrency: targetCurrency,
                    defaultRate: defaultRate,
                    onCurrency: selectCurrency,
                    canStepPrevious: canStepTray(-1),
                    canStepNext: canStepTray(1),
                    onPrevious: { stepTray(-1) },
                    onNext: { stepTray(1) },
                    onClose: {
                        activeTrayField = nil
                        noteFocused = false
                    },
                    onSelectAccount: handleTrayAccountSelection,
                    onAddAccount: {
                        knownAccountIDsBeforeAdd = Set(model.ledger.activeAccounts.map(\.id))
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

    private var nativeHeroAmountBlock: some View {
        let isActive = activeTrayField == .amount || activeTrayField == .conversion
        let prefix: String = {
            if calculator.isEmpty { return "" }
            switch purchase.kind {
            case .expense: return "-"
            case .income: return "+"
            case .transfer: return ""
            }
        }()
        let digitsColor: Color = {
            if locked { return .secondary }
            if calculator.isEmpty { return .secondary.opacity(0.6) }
            if calculator.evaluatedCents == nil { return .red }
            return purchase.kind == .income ? Color.financeAccent : .primary
        }()

        return VStack(spacing: 6) {
            Button {
                guard !locked else { return }
                TrayHaptics.shared.selection()
                noteFocused = false
                tagsFocused = false
                withAnimation(.snappy(duration: 0.2)) {
                    activeTrayField = .amount
                }
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Text(selectedCurrency)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(locked ? .secondary : Color.financeAccent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(locked ? Color.primary.opacity(0.08) : Color.financeAccent.opacity(0.14))
                        )

                    HStack(spacing: 2) {
                        Text("\(prefix)\(calculator.displayText)")
                            .font(.system(size: 38, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(digitsColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)

                        if isActive && !locked {
                            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                .fill(Color.financeAccent)
                                .frame(width: 2.5, height: 30)
                        }
                    }

                    if locked {
                        Image(systemName: "lock.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(isActive && !locked ? Color.financeAccent.opacity(0.12) : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(locked)
            .accessibilityIdentifier("tray.field.amount")

            if hasFX {
                Button {
                    guard !locked else { return }
                    TrayHaptics.shared.selection()
                    noteFocused = false
                    tagsFocused = false
                    calculator.press(.equals)
                    withAnimation(.snappy(duration: 0.2)) {
                        activeTrayField = .conversion
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("≈ \(targetCurrency) \(MoneyInput.edit(conversion.converted(calculator.evaluatedCents ?? 0) ?? 0))")
                            .font(.caption.weight(.bold).monospacedDigit())
                        Text("· Rate \(RateFormat.edit(conversion.rate))")
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Color.financeCard, in: Capsule())
                    .overlay(Capsule().stroke(Color.financeAccent.opacity(0.28), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .accessibilityIdentifier("fx.converted.button")
            }
        }
    }

    private var nativeInsetFieldsCard: some View {
        let account = model.ledger.accounts.first(where: { $0.id == purchase.accountID })
        let destAccount = purchase.destinationAccountID.flatMap { id in
            model.ledger.accounts.first(where: { $0.id == id })
        }
        let categoryIcon = CategoryCatalog.icon(for: purchase.category, in: model.ledger, kind: purchase.kind)
        let categoryDisplay = purchase.category.replacingOccurrences(of: "/", with: " · ")

        return VStack(spacing: 0) {
            if purchase.kind == .transfer {
                VStack(spacing: 0) {
                    nativeFieldRow(
                        icon: account?.kind.icon ?? "arrow.up.right.circle",
                        label: "From",
                        field: .from,
                        identifier: "tray.field.from",
                        disabled: locked
                    ) {
                        Text(account?.name ?? "Unknown account")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(locked ? .secondary : .primary)
                            .lineLimit(1)
                    }
                    .id(TransactionTrayField.from)

                    Divider().padding(.leading, 52)

                    nativeFieldRow(
                        icon: destAccount?.kind.icon ?? "arrow.down.left.circle",
                        label: "To",
                        field: .to,
                        identifier: "tray.field.to",
                        disabled: locked
                    ) {
                        Text(destAccount?.name ?? "Select account")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(destAccount == nil || locked ? .secondary : .primary)
                            .lineLimit(1)
                    }
                    .id(TransactionTrayField.to)
                }
                .overlay(alignment: .center) {
                    if !locked, let dest = purchase.destinationAccountID, dest != purchase.accountID {
                        Button {
                            TrayHaptics.shared.selection()
                            let oldFrom = purchase.accountID
                            purchase.accountID = dest
                            purchase.destinationAccountID = oldFrom
                            conversion.setRate(defaultRate)
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color.financeAccent)
                                .frame(width: 28, height: 28)
                                .background(Color.financePaper, in: Circle())
                                .overlay(Circle().stroke(Color.financeCard, lineWidth: 3))
                                .overlay(Circle().stroke(Color.financeAccent.opacity(0.28), lineWidth: 1))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Swap accounts")
                        .accessibilityIdentifier("expense.transfer.swap")
                    }
                }
            } else {
                nativeFieldRow(
                    icon: account?.kind.icon ?? "creditcard",
                    label: purchase.kind == .income ? "Deposit to" : "Account",
                    field: .account,
                    identifier: "tray.field.account",
                    disabled: locked
                ) {
                    Text(account?.name ?? "Unknown account")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(locked ? .secondary : .primary)
                        .lineLimit(1)
                }
                .id(TransactionTrayField.account)

                Divider().padding(.leading, 52)

                nativeFieldRow(
                    icon: categoryIcon,
                    label: "Category",
                    field: .category,
                    identifier: "tray.field.category",
                    disabled: false
                ) {
                    Text(categoryDisplay)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(purchase.isUncategorized ? .secondary : .primary)
                        .lineLimit(1)
                        .accessibilityLabel(purchase.category)
                }
                .id(TransactionTrayField.category)
            }

            Divider().padding(.leading, 52)

            nativeFieldRow(
                icon: "calendar",
                label: "Date",
                field: .date,
                identifier: "tray.field.date",
                disabled: locked
            ) {
                Text(nativeFormattedDate(purchase.date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(locked ? .secondary : .primary)
                    .lineLimit(1)
            }
            .id(TransactionTrayField.date)

            Divider().padding(.leading, 52)

            nativeNoteRow
                .id(TransactionTrayField.note)
        }
        .padding(.vertical, 4)
        .registrySurface()
    }

    private func nativeFieldRow<ValueContent: View>(
        icon: String,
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
            noteFocused = false
            tagsFocused = false
            withAnimation(.snappy(duration: 0.2)) {
                activeTrayField = field
            }
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isActive ? Color.financeAccent : Color.financePaper)
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isActive ? theme.onAccent : Color.secondary)
                }

                Text(label)
                    .font(.subheadline.weight(isActive ? .semibold : .medium))
                    .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                    .lineLimit(1)

                Spacer(minLength: 10)

                value()
            }
            .padding(.horizontal, 12)
            .frame(minHeight: max(40, styleDebug.formRowHeight - 2))
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isActive ? Color.financeAccent.opacity(0.12) : Color.clear)
            )
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    private var nativeNoteRow: some View {
        let isActive = activeTrayField == .note || noteFocused
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isActive ? Color.financeAccent : Color.financePaper)
                    .frame(width: 28, height: 28)
                Image(systemName: "text.alignleft")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isActive ? theme.onAccent : Color.secondary)
            }

            Text("Note")
                .font(.subheadline.weight(isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                .lineLimit(1)

            TextField("Add a note", text: $purchase.title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.trailing)
                .submitLabel(.done)
                .onSubmit {
                    noteFocused = false
                    activeTrayField = nil
                }
                .focused($noteFocused)
                .accessibilityIdentifier("tray.field.note")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: max(40, styleDebug.formRowHeight - 2))
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isActive ? Color.financeAccent.opacity(0.12) : Color.clear)
        )
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            noteFocused = true
        }
    }

    private func nativeOptionalChipStrip(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        let tagCount = purchase.tags.count
        let tagLabel: String = {
            if tagCount == 0 { return "Tags" }
            if tagCount == 1, let first = purchase.tags.first { return "#\(first)" }
            return "\(tagCount) tags"
        }()

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    TrayHaptics.shared.selection()
                    noteFocused = false
                    tagsFocused = false
                    activeTrayField = nil
                    scheduling = (try? preview?.get()) ?? candidate ?? purchase
                } label: {
                    nativeOptionChipLabel(icon: "repeat", title: "Repeat", filled: false)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Repeat or installment")
                .accessibilityIdentifier("expense.repInst")

                if purchase.kind == .expense {
                    let hasSplit = !split.friends.isEmpty
                    Button {
                        TrayHaptics.shared.selection()
                        noteFocused = false
                        tagsFocused = false
                        activeTrayField = nil
                        showingSplit = true
                    } label: {
                        nativeOptionChipLabel(
                            icon: "person.2",
                            title: hasSplit ? "Split · \(split.friends.count + 1)" : "Split",
                            filled: hasSplit,
                            disabled: candidate == nil
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(candidate == nil)
                    .accessibilityIdentifier("expense.split")
                }

                Button {
                    TrayHaptics.shared.selection()
                    noteFocused = false
                    activeTrayField = nil
                    withAnimation(.snappy(duration: 0.2)) {
                        showingTagsEditor = true
                    }
                    tagsFocused = true
                } label: {
                    nativeOptionChipLabel(
                        icon: "number",
                        title: tagLabel,
                        filled: tagCount > 0 || showingTagsEditor || tagsFocused
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("expense.tags.toggle")

                ReceiptsCardView(
                    attachments: receiptTracker.attachments,
                    isImporting: $isImportingReceipts,
                    isCancelled: cancelled,
                    compactChip: true,
                    onBeginCapture: {
                        noteFocused = false
                        tagsFocused = false
                        activeTrayField = nil
                    },
                    onAdd: { attachment in
                        guard !cancelled && !saved else {
                            ReceiptFileStore.shared.delete(attachment)
                            return
                        }
                        receiptTracker.append(attachment)
                        purchase.receipts = receiptTracker.attachments
                    },
                    onRemove: { id in
                        receiptTracker.remove(id: id)
                        purchase.receipts = receiptTracker.attachments
                    }
                )
            }
            .padding(.vertical, 2)
        }
    }

    private func nativeOptionChipLabel(
        icon: String,
        title: String,
        filled: Bool,
        disabled: Bool = false
    ) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
            Text(title)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(disabled ? Color.secondary.opacity(0.4) : (filled ? Color.financeAccent : .secondary))
        .padding(.horizontal, 11)
        .frame(height: 32)
        .background(
            Capsule()
                .fill(filled ? Color.financeAccent.opacity(0.14) : Color.financeCard)
        )
        .overlay(
            Capsule()
                .stroke(filled ? Color.financeAccent.opacity(0.32) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var nativeTagsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "number")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                TextField("Add tags (comma or space)", text: $tagInput)
                    .font(.subheadline.weight(.medium))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($tagsFocused)
                    .accessibilityIdentifier("expense.tags.input")
                    .onChange(of: tagsFocused) { _, focused in
                        if focused {
                            activeTrayField = nil
                        } else {
                            commitTags()
                            if purchase.tags.isEmpty { showingTagsEditor = false }
                        }
                    }
                    .onChange(of: tagInput) { _, input in
                        guard let separator = input.lastIndex(where: { $0 == "," || $0.isWhitespace }) else { return }
                        let tokens = input[...separator].split { $0 == "," || $0.isWhitespace }.map(String.init)
                        purchase.tags = Purchase.normalizeTags(purchase.tags + tokens)
                        tagInput = String(input[input.index(after: separator)...])
                    }
                    .onSubmit { commitTags() }

                if tagsFocused {
                    Button("Done") { tagsFocused = false }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.financeAccent)
                }
            }

            if tagsFocused || !purchase.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(purchase.tags, id: \.self) { tag in
                            Button {
                                purchase.tags.removeAll { $0 == tag }
                            } label: {
                                HStack(spacing: 4) {
                                    Text("#\(tag)")
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.financeAccent)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Color.financeAccent.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove tag \(tag)")
                        }
                        if tagsFocused {
                            ForEach(model.ledger.allTags, id: \.self) { tag in
                                if !purchase.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                                    Button {
                                        purchase.tags.append(tag)
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: "plus")
                                                .font(.system(size: 9, weight: .bold))
                                            Text(tag)
                                        }
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Color.financePaper, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .registrySurface()
        .onChange(of: activeTrayField) { _, field in
            if field != nil { tagsFocused = false }
        }
    }

    private func nativeSplitSummaryCard(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                noteFocused = false
                tagsFocused = false
                activeTrayField = nil
                showingSplit = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "person.2")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.financeAccent)
                    Text("Split summary")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(split.people)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.financeAccent)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            .disabled(candidate == nil)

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
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .registrySurface()
    }

    private var nativeReceiptsThumbnailsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "paperclip")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                Text("Receipts")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(receiptTracker.attachments.count)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.financeAccent.opacity(0.14), in: Capsule())
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(receiptTracker.attachments) { attachment in
                        VStack(alignment: .leading, spacing: 4) {
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    noteFocused = false
                                    tagsFocused = false
                                    activeTrayField = nil
                                    previewingReceipt = attachment
                                } label: {
                                    ReceiptThumbnailView(attachment: attachment, store: .shared, size: 68)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    receiptTracker.remove(id: attachment.id)
                                    purchase.receipts = receiptTracker.attachments
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 18))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Color.black.opacity(0.72))
                                }
                                .buttonStyle(.plain)
                                .offset(x: 5, y: -5)
                            }
                            .padding(.top, 5)
                            .padding(.trailing, 5)

                            Text(attachment.fileName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .frame(width: 68, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .registrySurface()
    }

    private func nativeFormattedDate(_ date: Date) -> String {
        let dayMonth = EditorialDateFormat.dayMonth(date, calendar: calendar, locale: locale, timeZone: timeZone)
        if calendar.isDateInToday(date) {
            return "Today, \(dayMonth)"
        }
        if calendar.isDateInYesterday(date) {
            return "Yesterday, \(dayMonth)"
        }
        let weekday = date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(weekday: .abbreviated)",
                locale: locale,
                timeZone: timeZone,
                calendar: calendar
            )
        )
        let full = EditorialDateFormat.dayMonthYear(date, calendar: calendar, locale: locale, timeZone: timeZone)
        return "\(weekday), \(full)"
    }

    private func trayForm(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        HStack(spacing: 4) {
                            trayRow(label: "Date", field: .date, identifier: "tray.field.date",
                                    disabled: locked, showsDivider: false) {
                                Text(formattedTrayDate(purchase.date))
                                    .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                                    .foregroundStyle(locked ? .secondary : .primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            Button {
                                TrayHaptics.shared.selection()
                                noteFocused = false
                                tagsFocused = false
                                activeTrayField = nil
                                scheduling = (try? preview?.get()) ?? candidate ?? purchase
                            } label: {
                                Text("Rep/Inst.")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.financeAccent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.financeAccent.opacity(0.1), in: Capsule())
                                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                                    .fixedSize()
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Repeat or installment")
                            .accessibilityIdentifier("expense.repInst")
                        }
                        trayDivider(isActive: activeTrayField == .date)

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
                                    Image(systemName: CategoryCatalog.icon(for: purchase.category, in: model.ledger, kind: purchase.kind))
                                        .font(.system(size: styleDebug.fieldValueSize, weight: .semibold))
                                        .foregroundStyle(purchase.isUncategorized ? Color.secondary : Color.financeAccent)
                                    Text(purchase.category)
                                        .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                                        .foregroundStyle(purchase.isUncategorized ? .secondary : .primary)
                                        .lineLimit(1)
                                }
                            }
                        }

                        HStack(spacing: 4) {
                            trayRow(label: "Amount", field: .amount, identifier: "tray.field.amount", disabled: locked, showsDivider: false) {
                                Text("\(selectedCurrency) \(calculator.displayText)")
                                    .font(.system(size: styleDebug.amountValueSize, weight: .semibold).monospacedDigit())
                                    .foregroundStyle(amountForegroundColor)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                            if hasFX {
                                Button {
                                    TrayHaptics.shared.selection()
                                    noteFocused = false
                                    calculator.press(.equals)
                                    activeTrayField = .conversion
                                } label: {
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("\(targetCurrency) \(MoneyInput.edit(conversion.converted(calculator.evaluatedCents ?? 0) ?? 0))")
                                            .font(.subheadline.bold().monospacedDigit())
                                        Text("Rate: \(RateFormat.edit(conversion.rate))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .frame(minHeight: 44)
                                }
                                .disabled(locked)
                                .accessibilityIdentifier("fx.converted.button")
                            }
                        }
                        trayDivider(isActive: activeTrayField == .amount || activeTrayField == .conversion)

                        trayNoteRow
                        trayDivider(isActive: tagsFocused)
                        tagsRow
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .registrySurface()

                    if locked {
                        Text(lockedFooterText)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    } else if purchase.kind == .transfer && purchase.destinationAccountID == nil && model.ledger.activeAccounts.count < 2 {
                        Text("Add a second account to record a transfer.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }

                    if purchase.kind == .expense {
                        traySplitCard(candidate: candidate, preview: preview)
                    }

                    ReceiptsCardView(
                        attachments: receiptTracker.attachments,
                        isImporting: $isImportingReceipts,
                        isCancelled: cancelled,
                        onBeginCapture: {
                            noteFocused = false
                            tagsFocused = false
                            activeTrayField = nil
                        },
                        onAdd: { attachment in
                            guard !cancelled && !saved else {
                                ReceiptFileStore.shared.delete(attachment)
                                return
                            }
                            receiptTracker.append(attachment)
                            purchase.receipts = receiptTracker.attachments
                        },
                        onRemove: { id in
                            receiptTracker.remove(id: id)
                            purchase.receipts = receiptTracker.attachments
                        }
                    )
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
                    conversion: $conversion,
                    selectedCurrency: selectedCurrency,
                    targetCurrency: targetCurrency,
                    defaultRate: defaultRate,
                    onCurrency: selectCurrency,
                    canStepPrevious: canStepTray(-1),
                    canStepNext: canStepTray(1),
                    onPrevious: { stepTray(-1) },
                    onNext: { stepTray(1) },
                    onClose: {
                        activeTrayField = nil
                        noteFocused = false
                    },
                    onSelectAccount: handleTrayAccountSelection,
                    onAddAccount: {
                        knownAccountIDsBeforeAdd = Set(model.ledger.activeAccounts.map(\.id))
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
        showsDivider: Bool = true,
        @ViewBuilder value: () -> ValueContent
    ) -> some View {
        let isActive = activeTrayField == field
        return Button {
            guard !disabled else { return }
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
                        .lineLimit(1)
                        .frame(width: trayLabelWidth, alignment: .leading)
                    value()
                    Spacer(minLength: 0)
                }
                .frame(minHeight: styleDebug.formRowHeight)
                if showsDivider {
                    trayDivider(isActive: isActive)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    private func trayDivider(isActive: Bool) -> some View {
        Rectangle()
            .fill(isActive ? Color.financeAccent : Color.primary.opacity(0.1))
            .frame(height: isActive ? 2 : 1)
    }

    private var tagsRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                Text("Tags")
                    .font(.system(size: styleDebug.fieldLabelSize, weight: .medium))
                    .foregroundStyle(tagsFocused ? Color.financeAccent : .secondary)
                    .frame(width: trayLabelWidth, alignment: .leading)
                TextField("Add tags", text: $tagInput)
                    .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($tagsFocused)
                    .accessibilityIdentifier("expense.tags.input")
                    .onChange(of: tagsFocused) { _, focused in
                        if focused { activeTrayField = nil } else { commitTags() }
                    }
                    .onChange(of: tagInput) { _, input in
                        guard let separator = input.lastIndex(where: { $0 == "," || $0.isWhitespace }) else { return }
                        let tokens = input[...separator].split { $0 == "," || $0.isWhitespace }.map(String.init)
                        purchase.tags = Purchase.normalizeTags(purchase.tags + tokens)
                        tagInput = String(input[input.index(after: separator)...])
                    }
                    .onSubmit { commitTags() }
                if tagsFocused {
                    Button("Done") { tagsFocused = false }.font(.subheadline.bold())
                }
            }
            .frame(minHeight: 38)
            if tagsFocused || !purchase.tags.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(purchase.tags, id: \.self) { tag in
                            Button("#" + tag, systemImage: "xmark") { purchase.tags.removeAll { $0 == tag } }
                                .accessibilityLabel("Remove tag " + tag)
                        }
                        if tagsFocused {
                            ForEach(model.ledger.allTags, id: \.self) { tag in
                                if !purchase.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                                    Button(tag, systemImage: "plus") { purchase.tags.append(tag) }
                                        .tint(.secondary)
                                }
                            }
                        }
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }
                .scrollIndicators(.hidden)
            }
        }
        .onChange(of: activeTrayField) { _, field in
            if field != nil { tagsFocused = false }
        }
    }

    private func commitTags() {
        purchase.tags = Purchase.normalizeTags(purchase.tags + [tagInput])
        tagInput = ""
    }

    private var trayNoteRow: some View {
        let isActive = activeTrayField == .note || noteFocused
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
                        noteFocused = false
                        activeTrayField = nil
                    }
                    .focused($noteFocused)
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
                noteFocused = false
                tagsFocused = false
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

    private func switchKind(to newKind: Purchase.Kind) {
        guard !locked, newKind != purchase.kind else { return }
        let changesTransfer = purchase.kind == .transfer || newKind == .transfer
        purchase.kind = newKind

        // Ensure category belongs to the new kind
        let groups = CategoryCatalog.groups(for: newKind, in: model.ledger)
        let matchesKind = groups.contains { group in
            group.paths.contains(purchase.category)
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
                purchase.destinationAccountID = model.ledger.activeAccounts.first(where: { $0.id != purchase.accountID })?.id
            }
        } else {
            purchase.destinationAccountID = nil
        }

        if changesTransfer {
            foreignCurrency = nil
            conversion.setRate(defaultRate)
            if activeTrayField == .conversion { activeTrayField = .amount }
        }

        // Remap active tray field if it doesn't apply to the new kind
        if let current = activeTrayField, current != .conversion {
            let valid = styleDebug.isNativeTransactionUI
                ? TransactionTrayField.nativeSequence(for: newKind, locked: locked)
                : TransactionTrayField.sequence(for: newKind, locked: locked)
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
        let priorSource = accountCurrency
        let priorTarget = targetCurrency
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
                guard let previousDest = purchase.destinationAccountID, previousDest != accountID else {
                    break
                }
                purchase.accountID = previousDest
            }
            purchase.destinationAccountID = accountID
            stepTray(1)
        default:
            break
        }
        if priorSource != accountCurrency || priorTarget != targetCurrency {
            if foreignCurrency == accountCurrency { foreignCurrency = nil }
            conversion.setRate(defaultRate)
        }
    }

    private func selectNewlyAddedAccountIfNeeded() {
        let added = model.ledger.activeAccounts.first { !knownAccountIDsBeforeAdd.contains($0.id) }
        guard let added else { return }
        handleTrayAccountSelection(added.id)
    }

    private func canStepTray(_ delta: Int) -> Bool {
        let seq = traySequence
        guard let current = activeTrayField,
              let index = seq.firstIndex(of: current == .conversion ? .amount : current) else { return false }
        let target = index + delta
        return seq.indices.contains(target)
    }

    private func stepTray(_ delta: Int) {
        let seq = traySequence
        guard let current = activeTrayField,
              let index = seq.firstIndex(of: current == .conversion ? .amount : current) else { return }
        let targetIndex = index + delta
        guard seq.indices.contains(targetIndex) else { return }
        let target = seq[targetIndex]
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
        return "Undo repayments from \(names) to change the amount, account or date. You can still edit the title, category, tags, receipts or split."
    }
}

struct SplitTotals: View {
    @Environment(AppModel.self) private var model
    let purchase: Purchase
    let prefix: String

    var body: some View {
        LabeledContent("Your share", value: model.money(purchase.personalShare, currency: model.accountCurrency(purchase.accountID)))
            .accessibilityIdentifier("\(prefix).personal")
        LabeledContent("Owed to you", value: model.money(purchase.outstanding, currency: model.accountCurrency(purchase.accountID)))
            .accessibilityIdentifier("\(prefix).owed")
    }
}
