import Application
import Domain
import SwiftUI

struct ScheduleEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var draft: RecurringSchedule
    @State private var installments: Int
    @State private var detailsExpanded = false
    @State private var choseDate = false
    @State private var errorMessage: String?
    @State private var saved = false
    private let editing: Bool
    private let transaction: Purchase?
    private let existingTransaction: Bool
    private let onSaved: (() -> Void)?

    nonisolated static func sanitizedCategory(_ category: String, kind: Purchase.Kind, in ledger: Ledger) -> String {
        let groups = CategoryCatalog.groups(for: kind, in: ledger)
        if kind == .transfer {
            return groups.first?.name ?? "Transfer"
        }
        let validPaths = groups.flatMap(\.paths)
        if !Purchase.isUncategorizedCategory(category),
           let exact = validPaths.first(where: { $0.caseInsensitiveCompare(category) == .orderedSame }) {
            return exact
        }
        return validPaths.first ?? "Other"
    }

    init(schedule: RecurringSchedule, editing: Bool = false, transaction: Purchase? = nil,
         existingTransaction: Bool = false, onSaved: (() -> Void)? = nil) {
        _draft = State(initialValue: schedule)
        _installments = State(initialValue: schedule.totalInstallments ?? 3)
        self.editing = editing
        self.transaction = transaction
        self.existingTransaction = existingTransaction
        self.onSaved = onSaved
    }

    private var sourceCurrency: String { model.accountCurrency(draft.accountID) }
    private var targetCurrency: String? {
        guard draft.kind == .transfer, let destination = draft.destinationAccountID else { return nil }
        let target = model.accountCurrency(destination)
        return target == sourceCurrency ? nil : target
    }

    private var valid: Bool {
        !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.amount > 0 &&
            (draft.kind != .transfer || draft.destinationAccountID != nil) &&
            (targetCurrency == nil || (draft.destinationAmount ?? 0) > 0) &&
            (draft.endDate.map { calendar.startOfDay(for: $0) >= calendar.startOfDay(for: draft.nextDueDate) } ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Schedule type", selection: $draft.scheduleType) {
                        Text("Repeat").tag(RecurringSchedule.ScheduleType.recurring)
                        Text("Installment").tag(RecurringSchedule.ScheduleType.installment)
                    }
                    .pickerStyle(.segmented)
                    .disabled(draft.completedInstallments > 0)
                    .accessibilityIdentifier("schedule.type")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section {
                    if let transaction, transaction.total > 0 {
                        DisclosureGroup(isExpanded: $detailsExpanded) {
                            transactionFields
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(draft.title).font(.headline).foregroundStyle(.primary)
                                Text("\(model.accountName(draft.accountID)) · \(draft.category)")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            .lineLimit(1)
                        }
                    } else {
                        transactionFields
                    }
                    ScheduleAmountButton(title: draft.scheduleType == .installment ? "Per installment" : "Amount",
                                         currency: sourceCurrency, amount: $draft.amount, identifier: "schedule.amount")
                    if let targetCurrency {
                        ScheduleAmountButton(title: "Received", currency: targetCurrency,
                                             amount: Binding(get: { draft.destinationAmount ?? 0 },
                                                             set: { draft.destinationAmount = $0 }),
                                             identifier: "schedule.destinationAmount")
                    }
                } footer: {
                    if let transaction {
                        Text(existingTransaction
                             ? "The saved transaction stays unchanged. The schedule starts on the date below."
                             : "This creates a schedule. The first transaction posts when you confirm it or turn on auto-post.")
                        if !transaction.shares.isEmpty || !transaction.tags.isEmpty {
                            Text("Splits and tags apply only to individual transactions.")
                        }
                    }
                }
                .listRowBackground(Color.financeCard)

                timing

                Section {
                    Toggle("Auto-post", isOn: $draft.autoPost)
                        .accessibilityIdentifier("schedule.autoPost")
                    Picker("Reminder", selection: $draft.reminderLeadDays) {
                        Text("Off").tag(nil as Int?)
                        Text("On due day").tag(0)
                        Text("1 day before").tag(1)
                        Text("3 days before").tag(3)
                        Text("7 days before").tag(7)
                    }
                    .accessibilityIdentifier("schedule.reminder")
                } footer: {
                    Text(draft.autoPost
                         ? "Due transactions post automatically when you open the app, including any overdue payments."
                         : "Review each payment on Home before it posts. You can adjust the amount and date or skip it.")
                    if draft.reminderLeadDays != nil { Text("Reminders arrive at 9 AM local time.") }
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle(editing ? "Edit schedule" : "New schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saved)
                        .accessibilityIdentifier("schedule.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .broConfirmToolbarStyle(enabled: valid && !saved)
                        .disabled(!valid || saved)
                        .accessibilityIdentifier("schedule.save")
                }
            }
            .onAppear {
                if draft.kind != .transfer, (!editing || Purchase.isUncategorizedCategory(draft.category)) {
                    let sanitized = Self.sanitizedCategory(draft.category, kind: draft.kind, in: model.ledger)
                    if sanitized != draft.category {
                        if Purchase.isUncategorizedCategory(draft.title) {
                            draft.title = sanitized
                        }
                        draft.category = sanitized
                    }
                }
            }
            .onChange(of: draft.kind) {
                draft.category = CategoryCatalog.groups(for: draft.kind, in: model.ledger).first?.name ?? "Other"
                updateDestination()
            }
            .onChange(of: draft.accountID) { updateDestination() }
            .onChange(of: draft.destinationAccountID) { updateCredit() }
            .onChange(of: draft.amount) { updateCredit() }
            .onChange(of: draft.cadence) {
                guard existingTransaction, !choseDate, let transaction else { return }
                draft.nextDueDate = RecurringSchedule.nextDate(
                    after: transaction.date, cadence: draft.cadence, anchorDay: draft.anchorDay, calendar: calendar
                )
            }
            .alert("Couldn’t save schedule", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }

    @ViewBuilder private var transactionFields: some View {
        Picker("Transaction", selection: $draft.kind) {
            ForEach(Purchase.Kind.allCases, id: \.self) { kind in
                Text(kind.rawValue.capitalized).tag(kind)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("schedule.kind")
        TextField("Title", text: $draft.title)
            .submitLabel(.done)
            .accessibilityIdentifier("schedule.title")
        AccountPicker(title: draft.kind == .transfer ? "From" : "Account", selection: $draft.accountID)
            .accessibilityIdentifier("schedule.account")
        if draft.kind == .transfer {
            Picker("To", selection: $draft.destinationAccountID) {
                if draft.destinationAccountID == nil { Text("Add another account").tag(nil as UUID?) }
                ForEach(model.ledger.accounts.filter {
                    $0.id != draft.accountID && ($0.id == draft.destinationAccountID || (!$0.isArchived && !$0.isDeleted))
                }) { account in
                    Label(account.name, systemImage: account.kind.icon).tag(account.id)
                }
            }
            .accessibilityIdentifier("schedule.destination")
        } else {
            let groups = CategoryCatalog.groups(for: draft.kind, in: model.ledger)
            let validPaths = Set(groups.flatMap(\.paths))
            Picker("Category", selection: $draft.category) {
                if !validPaths.contains(draft.category) {
                    Label(draft.category, systemImage: CategoryCatalog.icon(for: draft.category, in: model.ledger, kind: draft.kind))
                        .tag(draft.category)
                }
                ForEach(groups) { group in
                    Section(group.name) {
                        ForEach(group.paths, id: \.self) { path in
                            Label(path, systemImage: CategoryCatalog.icon(for: path, in: model.ledger, kind: draft.kind))
                                .tag(path)
                        }
                    }
                }
            }
            .pickerStyle(.navigationLink)
            .accessibilityIdentifier("schedule.category")
        }
    }

    private var timing: some View {
        Section {
            Picker("Frequency", selection: $draft.cadence) {
                ForEach(RecurringSchedule.Cadence.allCases, id: \.self) { cadence in
                    Text(cadence.rawValue.capitalized).tag(cadence)
                }
            }
            .accessibilityIdentifier("schedule.cadence")
            CalendarDatePickerRow(
                title: editing ? "Next due" : "First due",
                selection: Binding(
                    get: { draft.nextDueDate },
                    set: { date in
                        choseDate = true
                        draft.anchorDay = calendar.component(.day, from: date)
                        draft.nextDueDate = date
                    }
                ),
                identifier: "schedule.date"
            )
            .onChange(of: draft.nextDueDate) {
                if let end = draft.endDate, end < draft.nextDueDate { draft.endDate = draft.nextDueDate }
            }
            if draft.scheduleType == .installment {
                Stepper(value: $installments, in: max(2, draft.completedInstallments + 1)...Int.max) {
                    LabeledContent("Installments", value: String(installments))
                        .monospacedDigit()
                }
                .accessibilityIdentifier("schedule.installments")
            }
            Toggle("End date", isOn: Binding(
                get: { draft.endDate != nil },
                set: { enabled in
                    draft.endDate = enabled ? RecurringSchedule.nextDate(after: draft.nextDueDate, cadence: draft.cadence,
                                                                         anchorDay: draft.anchorDay, calendar: calendar) : nil
                }
            ))
            if draft.endDate != nil {
                CalendarDatePickerRow(
                    title: "Ends",
                    selection: Binding(
                        get: { draft.endDate ?? draft.nextDueDate },
                        set: { draft.endDate = $0 }
                    ),
                    minDate: calendar.startOfDay(for: draft.nextDueDate)
                )
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private func updateDestination() {
        if draft.kind != .transfer {
            draft.destinationAccountID = nil
        } else if draft.destinationAccountID == nil || draft.destinationAccountID == draft.accountID {
            draft.destinationAccountID = model.ledger.activeAccounts.first { $0.id != draft.accountID }?.id
        }
        updateCredit()
    }

    private func updateCredit() {
        draft.destinationAmount = targetCurrency.map {
            model.ledger.convert(draft.amount, from: sourceCurrency, to: $0)
        }
    }

    private func save() async {
        guard valid, !saved else { return }
        saved = true
        var schedule = draft
        schedule.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        schedule.totalInstallments = draft.scheduleType == .installment ? installments : nil
        do {
            if schedule.reminderLeadDays != nil, try await !ScheduleReminderService.requestAccess() {
                throw LedgerError.invalid("Allow notifications in iPhone Settings or turn off the reminder to save.")
            }
            try model.saveSchedule(schedule, calendar: calendar)
            onSaved?()
            dismiss()
        } catch {
            saved = false
            errorMessage = error.localizedDescription
        }
    }
}

struct ScheduleAmountButton: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(StyleDebugStore.self) private var styleDebug
    let title: String
    let currency: String
    @Binding var amount: Int64
    let identifier: String
    @State private var entering = false
    @State private var calculator = CalculatorEngine()
    @State private var revealing = false

    var body: some View {
        Button {
            calculator = CalculatorEngine(initialCents: amount)
            revealing = !privacy.hideBalances || amount == 0
            entering = true
        } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer(minLength: 8)
                privacy.amountText("\(currency) \(MoneyInput.edit(amount))")
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.financeAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .sheet(isPresented: $entering) {
            NavigationStack {
                VStack(spacing: 10) {
                    HStack {
                        Text(revealing ? "\(currency) \(calculator.displayText)" : "••••")
                            .font(.title.bold().monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .foregroundStyle(!calculator.isEmpty && calculator.evaluatedCents == nil ? Color.red : .primary)
                        if privacy.hideBalances {
                            Button(revealing ? "Hide amount" : "Show amount",
                                   systemImage: revealing ? "eye.slash" : "eye") { revealing.toggle() }
                                .labelStyle(.iconOnly)
                                .frame(width: 44, height: 44)
                        }
                    }
                    .padding(.horizontal)
                    .frame(maxHeight: .infinity)
                    CalculatorKeypadView(calculator: $calculator) {
                        guard let cents = calculator.evaluatedCents else { return }
                        amount = cents
                        entering = false
                    }
                    .frame(height: styleDebug.trayHeight)
                    .background(Color.financeCard.ignoresSafeArea(edges: .bottom))
                }
                .background(Color.financePaper)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { entering = false }
                            .accessibilityIdentifier(identifier + ".cancel")
                    }
                }
            }
            .presentationDetents([.height(styleDebug.trayHeight + 162), .large])
            .interactiveDismissDisabled()
        }
    }
}
