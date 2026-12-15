import Application
import Domain
import Foundation
import SwiftUI

enum ExpenseFlowSequence {
    static func fields(for kind: Purchase.Kind, locked: Bool) -> [TransactionTrayField] {
        if locked {
            return kind == .transfer ? [.note] : [.note, .category]
        }
        switch kind {
        case .expense, .income:
            return [.amount, .note, .account, .category]
        case .transfer:
            return [.amount, .note, .from, .to]
        }
    }
}

struct ExpenseView: View {
    @Environment(AppModel.self) private var model
    let purchase: Purchase?
    var initialDate: Date = .now
    var prefill: ShortcutAddTransactionPayload? = nil
    var onSaved: ((Date) -> Void)?

    private var initialAccount: Account? {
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
    @Environment(PrivacyLock.self) private var privacy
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
    @State private var showingMore = false
    @State private var showingReceipts = false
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
        _showingReceipts = State(initialValue: !purchase.receipts.isEmpty)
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
        ExpenseFlowSequence.fields(for: purchase.kind, locked: locked)
    }

    private var initialTrayField: TransactionTrayField {
        if let initialFieldOverride { return initialFieldOverride }
        return .amount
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
        let canSave = !saved && !isImportingReceipts && (try? preview?.get()) != nil

        NavigationStack {
            VStack(spacing: 0) {
                editorialHeader(canSave: canSave, preview: preview)
                    .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                    .background(Color.financePaper)

                editorialCanvas(candidate: candidate, preview: preview)
            }
            .background(Color.financePaper)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if noteFocused {
                    floatingKeyboardBar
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
                    tagsFocused = false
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
    }

    // MARK: - Editorial Header

    private func editorialHeader(canSave: Bool, preview: Result<Purchase, any Error>?) -> some View {
        HStack(spacing: 10) {
            Button {
                cancelled = true
                receiptTracker.cancelEdit(using: ReceiptFileStore.shared)
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Color.financeCard, in: Circle())
                    .overlay(Circle().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel")
            .accessibilityIdentifier("expense.cancel")

            kindSwitcher

            Button {
                saveTransaction(preview: preview)
            } label: {
                Text(editing ? "Update" : "Save")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(canSave ? theme.onAccent : Color.secondary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .frame(minHeight: 36)
                    .background(
                        Capsule().fill(canSave ? Color.financeAccent : Color.financeCard)
                    )
                    .overlay(
                        Capsule().stroke(
                            canSave ? Color.financeAccent : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
            .accessibilityIdentifier("expense.save")
        }
    }

    private func saveTransaction(preview: Result<Purchase, any Error>?) {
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

    private var kindSwitcher: some View {
        HStack(spacing: 0) {
            ForEach([Purchase.Kind.expense, .income, .transfer], id: \.self) { kind in
                let selected = purchase.kind == kind
                Button {
                    TrayHaptics.shared.selection()
                    withAnimation(.snappy(duration: 0.25)) { switchKind(to: kind) }
                } label: {
                    Text(kind.rawValue.capitalized)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(selected ? theme.onAccent : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity, minHeight: 30)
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
        .padding(3)
        .background(Color.financeCard, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .disabled(locked)
        .accessibilityIdentifier("expense.kind")
    }

    // MARK: - Editorial Canvas

    private func editorialCanvas(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    amountHeroSection
                        .padding(.top, 10)

                    stepperRail(candidate: candidate, preview: preview)

                    summaryRibbon(candidate: candidate, preview: preview)

                    if locked {
                        Text(lockedFooterText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 2)
                    }

                    if showingMore {
                        moreOptionsCard(candidate: candidate, preview: preview)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    if showingReceipts || !receiptTracker.attachments.isEmpty {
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
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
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
                    onCategoryCommitted: advanceOrCloseTray,
                    onAmountConfirmed: advanceOrCloseTray
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color.financePaper)
    }

    // MARK: - Editorial Amount Hero

    private var amountHeroSection: some View {
        VStack(spacing: 12) {
            currencyAndFXPill

            Button {
                guard !locked else { return }
                TrayHaptics.shared.selection()
                noteFocused = false
                tagsFocused = false
                withAnimation(.snappy(duration: 0.2)) {
                    activeTrayField = .amount
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(MoneyInput.heroSymbol(for: selectedCurrency))
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(calculator.displayText)
                        .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(amountForegroundColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if activeTrayField == .amount && !locked {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(Color.financeAccent)
                            .frame(width: 2.5, height: 36)
                            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 3 }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(locked)
            .accessibilityLabel("\(selectedCurrency) \(calculator.displayText)")
            .accessibilityValue(calculator.displayText)
            .accessibilityIdentifier("tray.field.amount")

            inlineNotePill
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var currencyAndFXPill: some View {
        if locked {
            let lockedLabel: String = if hasFX, let converted = conversion.converted(calculator.evaluatedCents ?? 0) {
                "\(selectedCurrency) ≈ \(targetCurrency) \(MoneyInput.edit(converted)) · Locked"
            } else {
                "\(selectedCurrency) · Locked by repayments"
            }
            HStack(spacing: 5) {
                Image(systemName: "lock.fill")
                    .font(.caption2.weight(.semibold))
                Text(lockedLabel)
                    .font(.caption.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.financeCard, in: Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        } else if purchase.kind != .transfer || hasFX {
            HStack(spacing: 8) {
                if purchase.kind != .transfer {
                    Button {
                        TrayHaptics.shared.selection()
                        noteFocused = false
                        tagsFocused = false
                        withAnimation(.snappy(duration: 0.2)) {
                            activeTrayField = .amount
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(selectedCurrency)
                                .font(.caption.weight(.bold))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundStyle(Color.financeAccent)
                    }
                    .buttonStyle(.plain)
                }

                if hasFX {
                    if purchase.kind != .transfer {
                        Text("·")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                    Button {
                        TrayHaptics.shared.selection()
                        noteFocused = false
                        tagsFocused = false
                        calculator.press(.equals)
                        withAnimation(.snappy(duration: 0.2)) {
                            activeTrayField = .conversion
                        }
                    } label: {
                        let converted = conversion.converted(calculator.evaluatedCents ?? 0) ?? 0
                        Text("≈ \(targetCurrency) \(MoneyInput.edit(converted))")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(activeTrayField == .conversion ? Color.financeAccent : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("fx.converted.button")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Color.financeCard, in: Capsule())
            .overlay(
                Capsule().stroke(
                    activeTrayField == .conversion ? Color.financeAccent : Color.primary.opacity(0.08),
                    lineWidth: activeTrayField == .conversion ? 1.5 : 1
                )
            )
        }
    }

    private var inlineNotePill: some View {
        HStack(spacing: 7) {
            Image(systemName: "pencil")
                .font(.caption.weight(.semibold))
                .foregroundStyle(noteFocused ? Color.financeAccent : .secondary)
                .onTapGesture {
                    tagsFocused = false
                    activeTrayField = .note
                    noteFocused = true
                }

            TextField("Add a note…", text: $purchase.title)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.leading)
                .submitLabel(canStepTray(1) ? .next : .done)
                .onSubmit {
                    if canStepTray(1) {
                        stepTray(1)
                    } else {
                        noteFocused = false
                        activeTrayField = nil
                    }
                }
                .focused($noteFocused)
                .accessibilityIdentifier("tray.field.note")

            if !noteFocused && !purchase.tags.isEmpty {
                Text(purchase.tags.prefix(2).map { "#\($0)" }.joined(separator: " "))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .lineLimit(1)
            } else if noteFocused && !purchase.title.isEmpty {
                Button {
                    purchase.title = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear note")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: 300)
        .background(Color.financeCard, in: Capsule())
        .overlay(
            Capsule().stroke(
                noteFocused ? Color.financeAccent : Color.primary.opacity(0.08),
                lineWidth: noteFocused ? 1.5 : 1
            )
        )
    }

    // MARK: - 5-Node Icon-First Stepper Rail

    private func stepperRail(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        let fromAccount = model.ledger.accounts.first(where: { $0.id == purchase.accountID })
        let toAccount = purchase.destinationAccountID.flatMap { destID in
            model.ledger.accounts.first(where: { $0.id == destID })
        }
        let parsedCategory = CategoryCatalog.parse(purchase.category)
        let splitBill = try? preview?.get()
        let splitActive = purchase.kind == .expense && !split.friends.isEmpty
        let splitCount = split.friends.count + 1
        let moreBadge = purchase.tags.count + (createdSchedule ? 1 : 0)

        return HStack(alignment: .top, spacing: 6) {
            // Node 1: Account / From
            let accountBalance = MoneyInput.compactDisplay(model.availableBalance(for: purchase.accountID), currency: accountCurrency)
            let accountTitle = fromAccount?.name ?? "Account"
            railNode(
                icon: fromAccount?.kind.icon ?? "building.columns.fill",
                title: accountTitle,
                subtitle: purchase.kind == .transfer ? "From" : privacy.mask(accountBalance),
                isSelected: activeTrayField == .account || activeTrayField == .from,
                isHighlighted: false,
                isDisabled: locked,
                badgeCount: nil,
                identifier: purchase.kind == .transfer ? "tray.field.from" : "tray.field.account",
                accessibilityLabel: purchase.kind == .transfer
                    ? "\(accountTitle), From"
                    : "\(accountTitle), \(privacy.accessibilityAmount(accountBalance))"
            ) {
                focusTrayField(purchase.kind == .transfer ? .from : .account)
            }

            // Node 2: Category / To
            if purchase.kind == .transfer {
                railNode(
                    icon: toAccount?.kind.icon ?? "arrow.right.circle",
                    title: toAccount?.name ?? "Select",
                    subtitle: "To",
                    isSelected: activeTrayField == .to,
                    isHighlighted: false,
                    isDisabled: locked,
                    badgeCount: nil,
                    identifier: "tray.field.to"
                ) {
                    focusTrayField(.to)
                }
            } else {
                railNode(
                    icon: CategoryCatalog.icon(for: purchase.category, in: model.ledger, kind: purchase.kind),
                    title: parsedCategory.sub ?? parsedCategory.parent,
                    subtitle: parsedCategory.sub != nil ? parsedCategory.parent : (purchase.isUncategorized ? "Choose" : "Category"),
                    isSelected: activeTrayField == .category,
                    isHighlighted: false,
                    isDisabled: false,
                    badgeCount: nil,
                    identifier: "tray.field.category",
                    accessibilityLabel: purchase.category
                ) {
                    focusTrayField(.category)
                }
            }

            // Node 3: Date (on-demand; excluded from ExpenseFlowSequence)
            railNode(
                icon: "calendar",
                title: railDatePrimary(purchase.date),
                subtitle: EditorialDateFormat.dayMonth(
                    purchase.date,
                    calendar: calendar,
                    locale: locale,
                    timeZone: timeZone
                ),
                isSelected: activeTrayField == .date,
                isHighlighted: false,
                isDisabled: locked,
                badgeCount: nil,
                identifier: "tray.field.date"
            ) {
                focusTrayField(.date)
            }

            // Node 4: Split (Expense only)
            if purchase.kind == .expense {
                let splitSubtitle: String = if splitActive, let bill = splitBill {
                    "You \(MoneyInput.compactDisplay(bill.personalShare, currency: accountCurrency))"
                } else if splitActive {
                    "Check split"
                } else {
                    "Just you"
                }
                railNode(
                    icon: "person.2.fill",
                    title: "Split",
                    subtitle: splitSubtitle,
                    isSelected: false,
                    isHighlighted: splitActive,
                    isDisabled: candidate == nil,
                    badgeCount: splitActive ? splitCount : nil,
                    identifier: "expense.split"
                ) {
                    noteFocused = false
                    tagsFocused = false
                    activeTrayField = nil
                    showingSplit = true
                }
            }

            // Node 5: More (Rep/Inst., Tags)
            railNode(
                icon: "slider.horizontal.3",
                title: "More",
                subtitle: purchase.tags.isEmpty ? "Rep · Tags" : "\(purchase.tags.count) \(purchase.tags.count == 1 ? "tag" : "tags")",
                isSelected: showingMore,
                isHighlighted: !purchase.tags.isEmpty,
                isDisabled: false,
                badgeCount: moreBadge > 0 ? moreBadge : nil,
                identifier: "expense.more"
            ) {
                if !tagInput.isEmpty {
                    commitTags()
                }
                noteFocused = false
                tagsFocused = false
                withAnimation(.snappy(duration: 0.2)) {
                    showingMore.toggle()
                    if showingMore {
                        activeTrayField = nil
                    }
                }
            }
        }
    }

    private func railNode(
        icon: String,
        title: String,
        subtitle: String,
        isSelected: Bool,
        isHighlighted: Bool,
        isDisabled: Bool,
        badgeCount: Int?,
        identifier: String,
        accessibilityLabel: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            guard !isDisabled else { return }
            TrayHaptics.shared.selection()
            action()
        } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    Circle()
                        .fill(
                            isSelected
                                ? Color.financeAccent
                                : (isHighlighted ? Color.financeAccent.opacity(0.18) : Color.financeCard)
                        )
                        .frame(width: 48, height: 48)
                        .overlay(
                            Circle().stroke(
                                isSelected || isHighlighted
                                    ? Color.financeAccent
                                    : Color.primary.opacity(0.08),
                                lineWidth: isSelected || isHighlighted ? 1.5 : 1
                            )
                        )
                        .overlay {
                            Image(systemName: icon)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(
                                    isSelected
                                        ? theme.onAccent
                                        : (isHighlighted ? Color.financeAccent : (isDisabled ? Color.secondary.opacity(0.5) : Color.primary))
                                )
                        }

                    if let badgeCount {
                        Text("\(badgeCount)")
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(theme.onAccent)
                            .frame(minWidth: 18, minHeight: 18)
                            .padding(.horizontal, 3)
                            .background(Color.financeAccent, in: Capsule())
                            .overlay(Capsule().stroke(Color.financePaper, lineWidth: 1.5))
                            .offset(x: 4, y: -3)
                    }
                }

                VStack(spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(
                            isDisabled
                                ? .secondary
                                : (isSelected || isHighlighted ? Color.financeAccent : .primary)
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)

                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.55 : 1)
        .modifier(OptionalAccessibilityLabelModifier(label: accessibilityLabel))
        .accessibilityIdentifier(identifier)
    }

    // MARK: - Summary Ribbon & Expandable Strips

    private func summaryRibbon(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        HStack(spacing: 10) {
            Group {
                if purchase.kind == .expense && !split.friends.isEmpty {
                    Button {
                        noteFocused = false
                        tagsFocused = false
                        activeTrayField = nil
                        showingSplit = true
                    } label: {
                        splitRibbonText(preview: preview)
                    }
                    .buttonStyle(.plain)
                    .disabled(candidate == nil)
                } else if purchase.kind == .transfer && purchase.destinationAccountID == nil && model.ledger.activeAccounts.count < 2 {
                    Text("Add a second account to record a transfer.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if !purchase.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(purchase.tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.financeAccent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.financeAccent.opacity(0.12), in: Capsule())
                            }
                        }
                    }
                } else {
                    Text(purchase.isUncategorized ? "Uncategorized · tap Category to file" : "Tap any icon above to edit")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                TrayHaptics.shared.selection()
                noteFocused = false
                tagsFocused = false
                withAnimation(.snappy(duration: 0.2)) {
                    showingReceipts.toggle()
                    if showingReceipts {
                        activeTrayField = nil
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "paperclip")
                        .font(.caption.weight(.semibold))
                    Text(receiptTracker.attachments.isEmpty ? "Receipt" : "Receipts · \(receiptTracker.attachments.count)")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(
                    showingReceipts || !receiptTracker.attachments.isEmpty
                        ? Color.financeAccent
                        : .primary
                )
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    (showingReceipts || !receiptTracker.attachments.isEmpty)
                        ? Color.financeAccent.opacity(0.12)
                        : Color.financeCard,
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(
                        (showingReceipts || !receiptTracker.attachments.isEmpty)
                            ? Color.financeAccent.opacity(0.35)
                            : Color.primary.opacity(0.08),
                        lineWidth: 1
                    )
                )
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityIdentifier("expense.receipts.toggle")
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder
    private func splitRibbonText(preview: Result<Purchase, any Error>?) -> some View {
        switch preview {
        case .success(let bill):
            let modeLabel = Text("\(split.mode == .equal ? "Split equally:" : "Split custom:") ")
                .foregroundStyle(.secondary)
            let personalText = Text("You \(MoneyInput.compactDisplay(bill.personalShare, currency: accountCurrency))")
                .fontWeight(.semibold)
                .foregroundStyle(.primary)
            let friendNames = Text(" · \(split.friends.map(\.name).joined(separator: " · "))")
                .foregroundStyle(.secondary)
            Text("\(modeLabel)\(personalText)\(friendNames)")
                .font(.caption)
                .lineLimit(1)
                .truncationMode(.tail)
                .accessibilityIdentifier("expense.personal")
        case .failure(let error):
            Text(error.localizedDescription)
                .font(.caption.weight(.medium))
                .foregroundStyle(.red)
                .lineLimit(2)
        case nil:
            Text("Enter an amount to split with \(split.friends.map(\.name).joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func moreOptionsCard(candidate: Purchase?, preview: Result<Purchase, any Error>?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "repeat")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Repeat or installment")
                        .font(.subheadline.weight(.semibold))
                    Text("Automate recurring bills or split across months")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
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
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.financeAccent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Repeat or installment")
                .accessibilityIdentifier("expense.repInst")
            }

            Divider()

            tagsRow
        }
        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        .padding(.vertical, EditorialLayoutMetrics.outerCardPadding)
        .registrySurface()
    }

    private var tagsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "number")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tagsFocused ? Color.financeAccent : .secondary)
                    .frame(width: 24)
                TextField("Add tags (space or comma)", text: $tagInput)
                    .font(.subheadline.weight(.medium))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($tagsFocused)
                    .accessibilityIdentifier("expense.tags.input")
                    .onChange(of: tagsFocused) { _, focused in
                        if focused {
                            noteFocused = false
                            activeTrayField = nil
                        } else {
                            commitTags()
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
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.financeAccent)
                }
            }
            if tagsFocused || !purchase.tags.isEmpty || !model.ledger.allTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(purchase.tags, id: \.self) { tag in
                            Button {
                                purchase.tags.removeAll { $0 == tag }
                            } label: {
                                Label("#\(tag)", systemImage: "xmark")
                                    .labelStyle(.titleAndIcon)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.financeAccent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.financeAccent.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove tag \(tag)")
                        }
                        ForEach(model.ledger.allTags, id: \.self) { tag in
                            if !purchase.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                                Button {
                                    purchase.tags.append(tag)
                                } label: {
                                    Label(tag, systemImage: "plus")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Color.financePaper, in: Capsule())
                                        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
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
        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
        .padding(.top, 6)
        .padding(.bottom, styleDebug.keyboardBarGap)
    }

    // MARK: - Helpers & State Transitions

    private var amountForegroundColor: Color {
        if locked { return .secondary }
        if calculator.isEmpty { return .secondary }
        return calculator.evaluatedCents == nil ? .red : .primary
    }

    private func focusTrayField(_ field: TransactionTrayField) {
        noteFocused = false
        tagsFocused = false
        withAnimation(.snappy(duration: 0.2)) {
            activeTrayField = field
        }
    }

    private func railDatePrimary(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yest." }
        return date.formatted(
            Date.VerbatimFormatStyle(
                format: "\(weekday: .abbreviated)",
                locale: locale,
                timeZone: timeZone,
                calendar: calendar
            )
        )
    }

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

        if let current = activeTrayField, current != .conversion, current != .date {
            let valid = ExpenseFlowSequence.fields(for: newKind, locked: locked)
            if !valid.contains(current) {
                switch (current, newKind) {
                case (.account, .transfer): activeTrayField = .from
                case (.from, _): activeTrayField = .account
                case (.category, .transfer): activeTrayField = .to
                case (.to, _): activeTrayField = .category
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
            advanceOrCloseTray()
        case .from:
            if accountID == purchase.destinationAccountID {
                purchase.destinationAccountID = purchase.accountID
            }
            purchase.accountID = accountID
            advanceOrCloseTray()
        case .to:
            if accountID == purchase.accountID {
                purchase.accountID = purchase.destinationAccountID ?? purchase.accountID
            }
            purchase.destinationAccountID = accountID
            advanceOrCloseTray()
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
            tagsFocused = false
            activeTrayField = .note
            noteFocused = true
        } else {
            noteFocused = false
            tagsFocused = false
            withAnimation(.snappy(duration: 0.2)) {
                activeTrayField = target
            }
        }
    }

    private func advanceOrCloseTray() {
        if canStepTray(1) {
            stepTray(1)
        } else {
            noteFocused = false
            withAnimation(.snappy(duration: 0.2)) {
                activeTrayField = nil
            }
        }
    }

    private var lockedFooterText: String {
        let names = purchase.shares.filter { share in
            purchase.repayments.contains { $0.shareID == share.id }
        }.map(\.name).formatted()
        return "Undo repayments from \(names) to change amount, account or date."
    }
}

private struct OptionalAccessibilityLabelModifier: ViewModifier {
    let label: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let label, !label.isEmpty {
            content.accessibilityLabel(label)
        } else {
            content
        }
    }
}
