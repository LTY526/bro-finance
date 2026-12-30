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
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.broTheme) private var theme
    @ScaledMetric(relativeTo: .largeTitle) private var heroAmountSize: CGFloat = 38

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
        TransactionTrayField.sequence(for: purchase.kind, locked: locked)
    }

    private var initialTrayField: TransactionTrayField {
        initialFieldOverride ?? .amount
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
                    .background(BroColor.paper)

                transactionForm(candidate: candidate, preview: preview)
            }
            .background(BroColor.paper)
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
                    let canSave = !saved && !isImportingReceipts && (try? preview?.get()) != nil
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
                    .broConfirmToolbarStyle(enabled: canSave)
                    .disabled(!canSave)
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
                } else if activeTrayField == .note {
                    activeTrayField = nil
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

    // MARK: - Top Controls

    private var kindSwitcher: some View {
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
                        .frame(minWidth: BroLayoutMetrics.minimumHitSize, minHeight: BroLayoutMetrics.minimumHitSize)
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
                        .frame(minWidth: BroLayoutMetrics.minimumHitSize, minHeight: BroLayoutMetrics.minimumHitSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(nextDisabled ? Color.secondary.opacity(0.4) : Color.primary)
                .disabled(nextDisabled)
                .accessibilityLabel("Next field")
                .accessibilityIdentifier("keyboard.next")
            }
            .padding(.horizontal, 4)
            .glassEffect(.regular.interactive(), in: .capsule)

            Spacer()

            Button {
                TrayHaptics.shared.selection()
                activeTrayField = nil
                noteFocused = false
            } label: {
                Text("Done")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(BroColor.accent)
                    .padding(.horizontal, 16)
                    .frame(minHeight: BroLayoutMetrics.minimumHitSize)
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

    // MARK: - Form Body

    private func transactionForm(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 10) {
                        heroAmountBlock
                            .id(TransactionTrayField.amount)

                        insetFieldsCard

                        optionalChipStrip(candidate: candidate, preview: preview)

                        if showingTagsEditor || tagsFocused || !purchase.tags.isEmpty {
                            tagsCard
                                .id("expense.tags.card")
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
                            splitSummaryCard(candidate: candidate, preview: preview)
                        }

                        if !receiptTracker.attachments.isEmpty {
                            receiptsThumbnailsCard
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.hidden)
                .background(BroColor.paper)
                .onChange(of: activeTrayField) { _, field in
                    guard let field else { return }
                    let target = field == .conversion ? .amount : field
                    Task { @MainActor in
                        await Task.yield()
                        withAnimation(.snappy(duration: 0.22)) {
                            proxy.scrollTo(target, anchor: .center)
                        }
                    }
                }
                .onChange(of: tagsFocused) { _, focused in
                    guard focused else { return }
                    Task { @MainActor in
                        await Task.yield()
                        withAnimation(.snappy(duration: 0.22)) {
                            proxy.scrollTo("expense.tags.card", anchor: .center)
                        }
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
        .background(BroColor.paper)
        .ignoresSafeArea(.container, edges: isScrollableTrayField ? .bottom : [])
    }

    private var isScrollableTrayField: Bool {
        switch activeTrayField {
        case .category, .account, .from, .to: true
        default: false
        }
    }

    private var heroAmountBlock: some View {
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
            if calculator.evaluatedCents == nil { return BroColor.statusNegative }
            return purchase.kind == .income ? BroColor.accent : .primary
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
                    BroStatusPill(selectedCurrency, tint: locked ? BroColor.statusNeutral : BroColor.accent)

                    HStack(spacing: 2) {
                        Text("\(prefix)\(calculator.displayText)")
                            .font(.system(size: min(heroAmountSize, 50), weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(digitsColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)

                        if isActive && !locked {
                            Capsule()
                                .fill(BroColor.accent)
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
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(locked)
            .accessibilityLabel("Amount, \(selectedCurrency) \(calculator.displayText)")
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
                    .foregroundStyle(BroColor.accent)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(BroColor.card, in: Capsule())
                    .overlay(Capsule().stroke(BroColor.accent.opacity(0.28), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(locked)
                .accessibilityIdentifier("fx.converted.button")
            }
        }
    }

    private var insetFieldsCard: some View {
        let account = model.ledger.accounts.first(where: { $0.id == purchase.accountID })
        let destAccount = purchase.destinationAccountID.flatMap { id in
            model.ledger.accounts.first(where: { $0.id == id })
        }
        let categoryIcon = CategoryCatalog.icon(for: purchase.category, in: model.ledger, kind: purchase.kind)
        let categoryDisplay = purchase.category.replacingOccurrences(of: "/", with: " · ")

        return VStack(spacing: BroLayoutMetrics.insetRowSpacing) {
            if purchase.kind == .transfer {
                VStack(spacing: BroLayoutMetrics.insetRowSpacing) {
                    fieldRow(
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

                    fieldRow(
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
                                .foregroundStyle(BroColor.accent)
                                .frame(width: 28, height: 28)
                                .background(BroColor.card, in: Circle())
                                .overlay(Circle().stroke(BroColor.accent.opacity(0.28), lineWidth: 1))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Swap accounts")
                        .accessibilityIdentifier("expense.transfer.swap")
                    }
                }
            } else {
                fieldRow(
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

                fieldRow(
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

            fieldRow(
                icon: "calendar",
                label: "Date",
                field: .date,
                identifier: "tray.field.date",
                disabled: locked
            ) {
                Text(formattedDate(purchase.date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(locked ? .secondary : .primary)
                    .lineLimit(1)
            }
            .id(TransactionTrayField.date)

            noteRow
                .id(TransactionTrayField.note)
        }
        .padding(BroLayoutMetrics.outerCardPadding)
        .broSurface()
    }

    private func fieldRow<ValueContent: View>(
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
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            fieldIconBadge(icon: icon, isActive: isActive)
                            Text(label)
                                .font(.subheadline.weight(isActive ? .semibold : .medium))
                                .foregroundStyle(isActive ? BroColor.accent : .secondary)
                        }
                        value()
                            .padding(.leading, 38)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                } else {
                    HStack(spacing: 10) {
                        fieldIconBadge(icon: icon, isActive: isActive)
                        Text(label)
                            .font(.subheadline.weight(isActive ? .semibold : .medium))
                            .foregroundStyle(isActive ? BroColor.accent : .secondary)
                            .lineLimit(1)
                        Spacer(minLength: 10)
                        value()
                    }
                }
            }
            .padding(.horizontal, BroLayoutMetrics.insetRowHorizontalPadding)
            .frame(minHeight: max(48, styleDebug.formRowHeight))
            .broInsetSubCard(highlighted: isActive)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityIdentifier(identifier)
    }

    private func fieldIconBadge(icon: String, isActive: Bool) -> some View {
        BroIconBadge(
            systemName: icon,
            active: isActive,
            size: 32,
            iconFont: .footnote.weight(.semibold),
            idleBackground: BroColor.card
        )
    }

    private var noteRow: some View {
        let isActive = activeTrayField == .note || noteFocused
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        fieldIconBadge(icon: "text.alignleft", isActive: isActive)
                        Text("Note")
                            .font(.subheadline.weight(isActive ? .semibold : .medium))
                            .foregroundStyle(isActive ? BroColor.accent : .secondary)
                    }
                    TextField("Add a note", text: $purchase.title)
                        .font(.subheadline.weight(.medium))
                        .submitLabel(.done)
                        .onSubmit {
                            noteFocused = false
                            activeTrayField = nil
                        }
                        .focused($noteFocused)
                        .padding(.leading, 42)
                        .accessibilityIdentifier("tray.field.note")
                }
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 10) {
                    fieldIconBadge(icon: "text.alignleft", isActive: isActive)

                    Text("Note")
                        .font(.subheadline.weight(isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? BroColor.accent : .secondary)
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
            }
        }
        .padding(.horizontal, BroLayoutMetrics.insetRowHorizontalPadding)
        .frame(minHeight: max(48, styleDebug.formRowHeight))
        .broInsetSubCard(highlighted: isActive)
        .contentShape(Rectangle())
        .onTapGesture {
            noteFocused = true
        }
    }

    private func optionalChipStrip(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        let tagCount = purchase.tags.count
        let tagLabel: String = {
            if tagCount == 0 { return "Tags" }
            if tagCount == 1, let first = purchase.tags.first { return first }
            return "\(tagCount) tags"
        }()

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: BroSpacing.sm) {
                BroFilterChip(
                    title: "Repeat",
                    systemImage: "repeat",
                    isSelected: false
                ) {
                    TrayHaptics.shared.selection()
                    noteFocused = false
                    tagsFocused = false
                    activeTrayField = nil
                    scheduling = (try? preview?.get()) ?? candidate ?? purchase
                }
                .accessibilityLabel("Repeat or installment")
                .accessibilityIdentifier("expense.repInst")

                if purchase.kind == .expense {
                    let hasSplit = !split.friends.isEmpty
                    BroFilterChip(
                        title: hasSplit ? "Split · \(split.friends.count + 1)" : "Split",
                        systemImage: "person.2",
                        isSelected: hasSplit,
                        isDisabled: candidate == nil
                    ) {
                        TrayHaptics.shared.selection()
                        noteFocused = false
                        tagsFocused = false
                        activeTrayField = nil
                        showingSplit = true
                    }
                    .accessibilityIdentifier("expense.split")
                }

                BroFilterChip(
                    title: tagLabel,
                    systemImage: "number",
                    isSelected: tagCount > 0 || showingTagsEditor || tagsFocused
                ) {
                    TrayHaptics.shared.selection()
                    noteFocused = false
                    activeTrayField = nil
                    withAnimation(.snappy(duration: 0.2)) {
                        showingTagsEditor = true
                    }
                    Task { @MainActor in
                        await Task.yield()
                        tagsFocused = true
                    }
                }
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
        }
    }

    private var tagsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "number")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BroColor.accent)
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
                        .foregroundStyle(BroColor.accent)
                }
            }

            if tagsFocused || !purchase.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(purchase.tags, id: \.self) { tag in
                            Button {
                                purchase.tags.removeAll { $0 == tag }
                            } label: {
                                BroFilterChipLabel(
                                    title: "#\(tag)",
                                    trailingSystemImage: "xmark",
                                    isSelected: true
                                )
                            }
                            .buttonStyle(.plain)
                            .hoverEffect()
                            .accessibilityLabel("Remove tag \(tag)")
                        }
                        if tagsFocused {
                            ForEach(model.ledger.allTags, id: \.self) { tag in
                                if !purchase.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                                    BroFilterChip(
                                        title: tag,
                                        systemImage: "plus",
                                        isSelected: false
                                    ) {
                                        purchase.tags.append(tag)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .broSurface()
        .onChange(of: activeTrayField) { _, field in
            if field != nil { tagsFocused = false }
        }
    }

    private func commitTags() {
        purchase.tags = Purchase.normalizeTags(purchase.tags + [tagInput])
        tagInput = ""
    }

    private func splitSummaryCard(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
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
                        .foregroundStyle(BroColor.accent)
                    Text("Split summary")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(split.people)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BroColor.accent)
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
                    .foregroundStyle(BroColor.statusNegative)
            case nil:
                EmptyView()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .broSurface()
    }

    private var receiptsThumbnailsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "paperclip")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(BroColor.accent)
                Text("Receipts")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                BroStatusPill("\(receiptTracker.attachments.count)")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(receiptTracker.attachments) { attachment in
                        let missing = !ReceiptFileStore.shared.fileExists(for: attachment)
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
                                .accessibilityIdentifier("expense.receipt.item.\(attachment.id.uuidString)")

                                Button {
                                    receiptTracker.remove(id: attachment.id)
                                    purchase.receipts = receiptTracker.attachments
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.headline)
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Color.black.opacity(0.72))
                                }
                                .buttonStyle(.plain)
                                .offset(x: 5, y: -5)
                                .accessibilityLabel("Remove \(attachment.fileName)")
                                .accessibilityIdentifier("expense.receipt.remove.\(attachment.id.uuidString)")
                            }
                            .padding(.top, 5)
                            .padding(.trailing, 5)

                            Text(missing ? "Missing in Files" : attachment.fileName)
                                .font(.caption2.weight(missing ? .semibold : .regular))
                                .foregroundStyle(missing ? BroColor.statusWarning : .secondary)
                                .lineLimit(1)
                                .frame(width: 68, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .broSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("expense.receipts.card")
    }

    // MARK: - State Transitions

    private func switchKind(to newKind: Purchase.Kind) {
        guard !locked, newKind != purchase.kind else { return }
        let changesTransfer = purchase.kind == .transfer || newKind == .transfer
        purchase.kind = newKind

        let groups = CategoryCatalog.groups(for: newKind, in: model.ledger)
        let matchesKind = groups.contains { group in
            group.paths.contains(purchase.category)
        }
        if !matchesKind {
            purchase.category = groups.first?.name ?? "Other"
        }

        if newKind != .expense {
            purchase.shares = []
            purchase.splitMethod = nil
            split = SplitDraft(purchase: purchase)
        }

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

        if let current = activeTrayField, current != .conversion {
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

    private func formattedDate(_ date: Date) -> String {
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
