import Domain
import Foundation
import SwiftUI

enum CreditCardDueMode: String, CaseIterable, Identifiable {
    case none = "None"
    case dayOfMonth = "Day of month"
    case daysAfterStatement = "Days after statement"
    var id: String { rawValue }
}

struct AccountDraft {
    var account: Account
    var opening: String
    var institution: String
    var last4: String
    var hasOpenedAt: Bool
    var openedAt: Date

    // Credit card config
    var creditLimitText: String
    var hasStatementDay: Bool
    var statementDay: Int
    var dueMode: CreditCardDueMode
    var dueDayOfMonth: Int
    var daysAfterStatement: Int

    // Loan config
    var loanMethod: LoanInterestMethod
    var loanPrincipalText: String
    var loanTenureText: String
    var loanRateText: String
    var overrideMonthlyPayment: Bool
    var monthlyPaymentText: String
    var paidInstallments: Int
    var hasLoanStartDate: Bool
    var loanStartDate: Date
    var loanInterestAccrual: LoanInterestAccrual
    var loanBillingDay: Int
    var hasChosenLoanBillingDay: Bool
    private let initialLoanRateText: String

    // Transfer-as-expense
    var transferExpenseCategory: String

    init(_ existing: Account?, defaultCurrency: String = "USD") {
        let acct = existing ?? Account(name: "", kind: .bank, currencyCode: defaultCurrency)
        account = acct
        institution = acct.institution ?? ""
        last4 = acct.last4 ?? ""
        hasOpenedAt = acct.openedAt != nil
        openedAt = acct.openedAt ?? .now
        let cents = acct.openingBalance
        opening = cents == 0 ? "" : MoneyInput.edit(acct.kind.isLiability ? -cents : cents)

        // Credit card
        let cc = acct.creditCardConfig
        creditLimitText = cc?.creditLimit.map { MoneyInput.edit($0) } ?? ""
        hasStatementDay = cc?.statementDay != nil
        statementDay = cc?.statementDay ?? 25
        switch cc?.dueDateRule {
        case .dayOfMonth(let day):
            dueMode = .dayOfMonth
            dueDayOfMonth = day
            daysAfterStatement = 20
        case .daysAfterStatement(let days):
            dueMode = .daysAfterStatement
            dueDayOfMonth = 1
            daysAfterStatement = days
        case nil:
            dueMode = .none
            dueDayOfMonth = 1
            daysAfterStatement = 20
        }

        // Loan
        let loan = acct.loanConfig
        loanMethod = loan?.interestMethod ?? .simple
        loanPrincipalText = loan.flatMap { $0.originalPrincipal > 0 ? MoneyInput.edit($0.originalPrincipal) : nil } ?? ""
        loanTenureText = String(loan?.tenureMonths ?? 60)
        let formattedRate = loan.flatMap {
            $0.currentAnnualRate > 0
                ? $0.currentAnnualRate.formatted(.number.precision(.fractionLength(2...3)).grouping(.never))
                : nil
        } ?? ""
        loanRateText = formattedRate
        initialLoanRateText = formattedRate
        overrideMonthlyPayment = loan?.monthlyPaymentOverride != nil
        monthlyPaymentText = loan?.monthlyPaymentOverride.map { MoneyInput.edit($0) } ?? ""
        paidInstallments = loan?.paidInstallments ?? 0
        hasLoanStartDate = loan?.startDate != nil
        loanStartDate = loan?.startDate ?? .now
        loanInterestAccrual = loan?.interestMethod == .reducingBalance ? (loan?.interestAccrual ?? .off) : .off
        loanBillingDay = loan?.interestBillingDay ?? Self.dayBefore(loan?.startDate ?? .now)
        hasChosenLoanBillingDay = loan?.interestBillingDay != nil

        transferExpenseCategory = acct.effectiveTransferExpenseCategory
    }

    var amount: Int64? { MoneyInput.parse(opening.isEmpty ? "0" : opening) }

    var parsedCreditLimit: Int64? {
        let trimmed = creditLimitText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return MoneyInput.parse(trimmed)
    }

    var creditLimitIsValid: Bool {
        let trimmed = creditLimitText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        guard let value = MoneyInput.parse(trimmed) else { return false }
        return (1...Ledger.maxMoneyCents).contains(value)
    }

    var parsedLoanPrincipal: Int64? {
        let trimmed = loanPrincipalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        return MoneyInput.parse(trimmed)
    }

    var loanPrincipalIsValid: Bool {
        guard let principal = parsedLoanPrincipal else { return false }
        return (1...Ledger.maxMoneyCents).contains(principal)
    }

    var parsedLoanTenure: Int? {
        let trimmed = loanTenureText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let months = Int(trimmed), (1...600).contains(months) else { return nil }
        return months
    }

    /// Calendar day (1...31) before `date`'s day-of-month; wraps day 1 to 31 (month end).
    static func dayBefore(_ date: Date, calendar: Calendar = .current) -> Int {
        let day = calendar.component(.day, from: date)
        return day > 1 ? day - 1 : 31
    }

    mutating func applyDefaultAccrualSetup() {
        if !hasLoanStartDate { hasLoanStartDate = true }
        if !hasChosenLoanBillingDay {
            loanBillingDay = Self.dayBefore(loanStartDate)
        }
    }

    var parsedLoanRate: Double? {
        let trimmed = loanRateText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        if trimmed.isEmpty { return 0 }
        guard let val = Double(trimmed), val.isFinite, (0.0...100.0).contains(val) else { return nil }
        return val
    }

    var parsedMonthlyOverride: Int64? {
        guard overrideMonthlyPayment else { return nil }
        let trimmed = monthlyPaymentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return MoneyInput.parse(trimmed)
    }

    var monthlyOverrideIsValid: Bool {
        guard overrideMonthlyPayment else { return true }
        guard let value = parsedMonthlyOverride else { return false }
        return (1...Ledger.maxMoneyCents).contains(value)
    }

    var previewLoanSummary: LoanSummary? {
        guard account.kind == .loan,
              loanMethod != .simple,
              loanPrincipalIsValid,
              let principal = parsedLoanPrincipal,
              let rate = parsedLoanRate,
              let clampedTenure = parsedLoanTenure else {
            return nil
        }
        let cfg = LoanConfig(
            interestMethod: loanMethod,
            originalPrincipal: principal,
            tenureMonths: clampedTenure,
            annualInterestRate: rate,
            monthlyPaymentOverride: monthlyOverrideIsValid ? parsedMonthlyOverride : nil,
            paidInstallments: min(max(0, paidInstallments), clampedTenure),
            startDate: hasLoanStartDate ? loanStartDate : nil
        )
        let balanceCents = -(amount ?? principal)
        return LoanCalculator.calculate(config: cfg, currentBalanceCents: balanceCents)
    }

    var result: Account? {
        var edited = account
        edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !edited.name.isEmpty, let amount else { return nil }
        edited.institution = institution
        edited.last4 = last4
        edited.openedAt = hasOpenedAt ? openedAt : nil
        edited.openingBalance = edited.kind.isLiability ? -amount : amount

        if edited.kind.supportsTransferAsExpense {
            edited.transferExpenseCategory = edited.countTransfersAsExpense ? transferExpenseCategory : nil
        } else {
            edited.countTransfersAsExpense = false
            edited.transferExpenseCategory = nil
        }

        if edited.kind == .creditCard {
            guard creditLimitIsValid else { return nil }
            if dueMode == .daysAfterStatement, !hasStatementDay { return nil }
            let dueRule: CreditCardDueDateRule? = switch dueMode {
            case .none: nil
            case .dayOfMonth: .dayOfMonth(dueDayOfMonth)
            case .daysAfterStatement: .daysAfterStatement(daysAfterStatement)
            }
            let cc = CreditCardConfig(
                creditLimit: parsedCreditLimit,
                statementDay: hasStatementDay ? statementDay : nil,
                dueDateRule: dueRule
            )
            edited.creditCardConfig = cc.isEmpty ? nil : cc
        } else {
            edited.creditCardConfig = nil
        }

        if edited.kind == .loan {
            if loanMethod == .simple {
                if let existing = edited.loanConfig, existing.lastSyncedAt != nil {
                    var kept = existing
                    kept.interestMethod = .simple
                    edited.loanConfig = kept
                } else {
                    edited.loanConfig = nil
                }
            } else {
                guard loanPrincipalIsValid,
                      let principal = parsedLoanPrincipal,
                      let rate = parsedLoanRate,
                      let clampedTenure = parsedLoanTenure,
                      monthlyOverrideIsValid else { return nil }
                var rateHistory = edited.loanConfig?.rateHistory ?? []
                let effectiveAnnualRate: Double
                let accrualEnabled = loanMethod == .reducingBalance && loanInterestAccrual != .off
                if loanRateText.trimmingCharacters(in: .whitespacesAndNewlines) == initialLoanRateText,
                   let existing = edited.loanConfig {
                    effectiveAnnualRate = existing.annualInterestRate
                } else {
                    effectiveAnnualRate = rate
                    if rateHistory.isEmpty, accrualEnabled, let oldRate = edited.loanConfig?.annualInterestRate, oldRate > 0 {
                        let baselineDate = min(loanStartDate, .now).addingTimeInterval(-1)
                        rateHistory.append(LoanRateChange(effectiveDate: baselineDate, annualInterestRate: oldRate, note: "Initial rate"))
                        rateHistory.append(LoanRateChange(effectiveDate: .now, annualInterestRate: rate))
                    } else if !rateHistory.isEmpty {
                        rateHistory.append(LoanRateChange(effectiveDate: .now, annualInterestRate: rate))
                    }
                }
                let lastSynced = edited.loanConfig?.lastSyncedAt
                let effectiveStartDate: Date? = (hasLoanStartDate || accrualEnabled) ? loanStartDate : nil
                edited.loanConfig = LoanConfig(
                    interestMethod: loanMethod,
                    originalPrincipal: principal,
                    tenureMonths: clampedTenure,
                    annualInterestRate: effectiveAnnualRate,
                    monthlyPaymentOverride: parsedMonthlyOverride,
                    paidInstallments: min(max(0, paidInstallments), clampedTenure),
                    startDate: effectiveStartDate,
                    rateHistory: rateHistory,
                    lastSyncedAt: lastSynced,
                    interestAccrual: accrualEnabled ? loanInterestAccrual : .off,
                    interestBillingDay: accrualEnabled ? loanBillingDay : nil
                )
            }
        } else {
            edited.loanConfig = nil
        }

        return edited
    }
}

struct AccountEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AccountDraft
    @State private var didApplyModelCurrency = false
    @State private var confirmingDelete = false
    @State private var errorTitle = "Couldn’t save account"
    @State private var errorMessage: String?
    private let isNew: Bool
    private let hasExplicitDefaultCurrency: Bool
    private let onDelete: (() -> Void)?

    init(account: Account?, defaultCurrency: String? = nil, onDelete: (() -> Void)? = nil) {
        isNew = account == nil
        hasExplicitDefaultCurrency = defaultCurrency != nil
        self.onDelete = onDelete
        _draft = State(initialValue: AccountDraft(account, defaultCurrency: defaultCurrency ?? "USD"))
    }

    private var isCurrencyLocked: Bool {
        !isNew && model.ledger.hasActivity(for: draft.account.id)
    }

    private var hasReservedSavings: Bool {
        !isNew && model.ledger.reservedAmount(for: draft.account.id) > 0
    }

    private var hasInvestmentValuations: Bool {
        guard !isNew,
              let stored = model.ledger.accounts.first(where: { $0.id == draft.account.id }) else {
            return false
        }
        return stored.kind == .investment && model.ledger.hasInvestmentValuations(for: stored.id)
    }

    private var hasBalanceAdjustments: Bool {
        guard !isNew,
              let stored = model.ledger.accounts.first(where: { $0.id == draft.account.id }) else {
            return false
        }
        return stored.kind == .loan && model.ledger.hasBalanceAdjustments(for: stored.id)
    }

    private var isKindLocked: Bool {
        hasInvestmentValuations || hasBalanceAdjustments
    }

    private var selectableKinds: [AccountKind] {
        hasReservedSavings ? AccountKind.allCases.filter(\.isLiquid) : AccountKind.allCases
    }

    private func defaultEnabledExpenseCategory(for kind: AccountKind) -> String {
        let enabled = CategoryCatalog.groups(for: .expense, in: model.ledger)
            .filter { !$0.isDisabled }
            .map(\.name)
        let preferred = kind.defaultTransferExpenseCategory
        if let match = enabled.first(where: { $0.caseInsensitiveCompare(preferred) == .orderedSame }) {
            return match
        }
        return enabled.first ?? preferred
    }

    private var expenseCategoryChoices: [String] {
        let enabled = CategoryCatalog.groups(for: .expense, in: model.ledger)
            .filter { !$0.isDisabled }
            .map(\.name)
        var result = enabled
        if !draft.transferExpenseCategory.isEmpty,
           !result.contains(where: { $0.caseInsensitiveCompare(draft.transferExpenseCategory) == .orderedSame }) {
            result.insert(draft.transferExpenseCategory, at: 0)
        }
        return result
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Account name", text: $draft.account.name)
                        .accessibilityIdentifier("account.name")
                    if isKindLocked {
                        LabeledContent("Type") {
                            Label(draft.account.kind.title, systemImage: draft.account.kind.icon)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("account.type")
                    } else {
                        Picker("Type", selection: $draft.account.kind) {
                            ForEach(selectableKinds, id: \.self) { kind in
                                Label(kind.title, systemImage: kind.icon).tag(kind)
                            }
                        }
                        .accessibilityIdentifier("account.type")
                        .onChange(of: draft.account.kind) { old, next in
                            if next.supportsTransferAsExpense,
                               !draft.account.countTransfersAsExpense,
                               (draft.transferExpenseCategory.isEmpty || draft.transferExpenseCategory == old.defaultTransferExpenseCategory) {
                                draft.transferExpenseCategory = defaultEnabledExpenseCategory(for: next)
                            }
                        }
                    }
                    if isCurrencyLocked {
                        LabeledContent("Currency", value: draft.account.currencyCode)
                            .accessibilityIdentifier("account.currency")
                    } else {
                        Picker("Currency", selection: $draft.account.currencyCode) {
                            ForEach(Ledger.supportedCurrencies, id: \.self) { code in
                                Text(code).tag(code)
                            }
                        }
                        .accessibilityIdentifier("account.currency")
                    }
                    Toggle("Include in totals", isOn: $draft.account.includeInTotals)
                        .accessibilityIdentifier("account.includeInTotals")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if hasInvestmentValuations && isCurrencyLocked {
                            Text("Type and currency are locked while this account has investment valuations.")
                        } else if hasInvestmentValuations {
                            Text("Type is locked while this account has investment valuations.")
                        } else if hasBalanceAdjustments && isCurrencyLocked {
                            Text("Type and currency are locked while this loan has balance sync adjustments.")
                        } else if hasBalanceAdjustments {
                            Text("Type is locked while this loan has balance sync adjustments.")
                        } else if hasReservedSavings && isCurrencyLocked {
                            Text("Account type is limited to liquid accounts while funds are reserved in savings goals. Currency is locked while this account has activity.")
                        } else if hasReservedSavings {
                            Text("Account type is limited to liquid accounts while funds are reserved in savings goals.")
                        } else if isCurrencyLocked {
                            Text("Currency is locked while this account has transactions, repayments, schedules, savings goals, valuations or balance adjustments.")
                        }
                        if !draft.account.includeInTotals {
                            Text("Excluded from Net worth, Available, and Debt totals on Accounts.")
                        }
                    }
                }
                .listRowBackground(BroColor.card)

                Section {
                    CalculatorAmountRow(
                        title: openingLabel,
                        currency: draft.account.currencyCode,
                        amountText: $draft.opening,
                        placeholder: MoneyInput.edit(0),
                        allowZero: true,
                        allowEmpty: true,
                        prominent: true,
                        identifier: "account.opening"
                    )
                } header: {
                    Text(openingLabel)
                } footer: {
                    if draft.amount == nil {
                        Text("Enter a positive amount or zero with up to two decimal places.")
                            .foregroundStyle(BroColor.statusNegative)
                    } else {
                        Text("Enter the amount before any purchases or repayments recorded here.")
                    }
                }
                .listRowBackground(BroColor.card)

                if draft.account.kind == .creditCard {
                    creditCardSection
                }

                if draft.account.kind == .loan {
                    loanSection
                }

                if draft.account.kind.supportsTransferAsExpense {
                    transferExpenseSection
                }

                Section {
                    TextField("Institution", text: $draft.institution)
                        .accessibilityIdentifier("account.institution")
                    TextField("Last 4 digits", text: $draft.last4)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .accessibilityIdentifier("account.last4")
                    Toggle("Set opening date", isOn: $draft.hasOpenedAt)
                        .accessibilityIdentifier("account.hasOpenedAt")
                    if draft.hasOpenedAt {
                        CalendarDatePickerRow(title: "Opening date", selection: $draft.openedAt, identifier: "account.openedAt")
                    }
                } header: {
                    Text("Optional details")
                } footer: {
                    Text("Optional opening date anchors when this account’s opening balance enters balance history.")
                }
                .listRowBackground(BroColor.card)

                Section {
                    Toggle("Show in Apple Shortcuts", isOn: $draft.account.displayAtShortcut)
                        .accessibilityIdentifier("account.displayAtShortcut")
                } header: {
                    Text("Shortcuts")
                } footer: {
                    Text("Allow Siri, Apple Shortcuts, and the Action Button to log transactions or check this account.")
                }
                .listRowBackground(BroColor.card)

                if !isNew {
                    let canDelete = model.ledger.canDeleteAccount(id: draft.account.id)
                    Section {
                        Button(draft.account.isArchived ? "Unarchive account" : "Archive account") {
                            do {
                                try model.setAccountArchived(!draft.account.isArchived, id: draft.account.id)
                                dismiss()
                            } catch {
                                errorTitle = "Couldn’t update account"
                                errorMessage = error.localizedDescription
                            }
                        }
                        .disabled(!draft.account.isArchived && !model.ledger.canArchiveAccount(id: draft.account.id))
                        .accessibilityIdentifier(draft.account.isArchived ? "account.unarchive" : "account.archive")
                        Button("Delete account", role: .destructive) {
                            confirmingDelete = true
                        }
                        .disabled(!canDelete)
                        .accessibilityIdentifier("account.delete")
                    } footer: {
                        if hasReservedSavings {
                            Text("Release or withdraw reserved savings goals before archiving or deleting this account.")
                        } else if canDelete {
                            Text("Past transactions using this account will remain in your history.")
                        } else {
                            Text("Keep at least one active account.")
                        }
                    }
                    .listRowBackground(BroColor.card)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(BroColor.paper)
            .navigationTitle(isNew ? "Add account" : "Edit account")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if isNew, !hasExplicitDefaultCurrency, !didApplyModelCurrency {
                    draft.account.currencyCode = model.currencyCode
                    didApplyModelCurrency = true
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("account.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let account = draft.result else { return }
                        do {
                            try model.saveAccount(account)
                            dismiss()
                        } catch {
                            errorTitle = "Couldn’t save account"
                            errorMessage = error.localizedDescription
                        }
                    }
                    .broConfirmToolbarStyle(enabled: draft.result != nil)
                    .disabled(draft.result == nil)
                    .accessibilityIdentifier("account.save")
                }
            }
            .alert("Delete account?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    do {
                        try model.deleteAccount(id: draft.account.id)
                        dismiss()
                        onDelete?()
                    } catch {
                        errorTitle = "Couldn’t delete account"
                        errorMessage = error.localizedDescription
                    }
                }
                .accessibilityIdentifier("account.deleteConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes \(draft.account.name) from your accounts list. Past transactions using this account will remain in your history.")
            }
            .alert(errorTitle, isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(BroColor.accent)
    }

    // MARK: - Credit Card Section

    private var creditCardSection: some View {
        Section {
            CalculatorAmountRow(
                title: "Credit limit",
                currency: draft.account.currencyCode,
                amountText: $draft.creditLimitText,
                placeholder: "Optional",
                allowZero: false,
                allowEmpty: true,
                identifier: "account.cc.limit"
            )

            Toggle("Statement day", isOn: $draft.hasStatementDay)
                .accessibilityIdentifier("account.cc.hasStatementDay")
                .onChange(of: draft.hasStatementDay) { _, next in
                    if !next, draft.dueMode == .daysAfterStatement {
                        draft.dueMode = .none
                    }
                }
            if draft.hasStatementDay {
                Picker("Statement day of month", selection: $draft.statementDay) {
                    ForEach(1...31, id: \.self) { day in
                        Text("Day \(day)").tag(day)
                    }
                }
                .accessibilityIdentifier("account.cc.statementDay")
            }

            Picker("Due date", selection: $draft.dueMode) {
                ForEach(CreditCardDueMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .accessibilityIdentifier("account.cc.dueMode")
            .onChange(of: draft.dueMode) { _, next in
                if next == .daysAfterStatement {
                    draft.hasStatementDay = true
                }
            }

            if draft.dueMode == .dayOfMonth {
                Picker("Due day", selection: $draft.dueDayOfMonth) {
                    ForEach(1...31, id: \.self) { day in
                        Text("Day \(day)").tag(day)
                    }
                }
                .accessibilityIdentifier("account.cc.dueDay")
            } else if draft.dueMode == .daysAfterStatement {
                Stepper("Days after statement: \(draft.daysAfterStatement)", value: $draft.daysAfterStatement, in: 1...60)
                    .accessibilityIdentifier("account.cc.daysAfterStatement")
            }
        } header: {
            Text("Credit card")
        } footer: {
            if !draft.creditLimitIsValid {
                Text("Enter a positive credit limit.")
                    .foregroundStyle(BroColor.statusNegative)
            } else {
                Text("Pending installment plans on this card automatically display as held limit against your credit limit.")
            }
        }
        .listRowBackground(BroColor.card)
    }

    // MARK: - Loan Section

    private var loanSection: some View {
        Section {
            Picker("Interest calculation", selection: $draft.loanMethod) {
                Text("Simple balance").tag(LoanInterestMethod.simple)
                Text("Reducing balance (Mortgage / EIR)").tag(LoanInterestMethod.reducingBalance)
                Text("Flat rate (Rule of 78)").tag(LoanInterestMethod.flatRate)
            }
            .accessibilityIdentifier("account.loan.method")

            if draft.loanMethod != .simple {
                CalculatorAmountRow(
                    title: "Loan amount",
                    currency: draft.account.currencyCode,
                    amountText: $draft.loanPrincipalText,
                    placeholder: "0.00",
                    allowZero: false,
                    allowEmpty: true,
                    identifier: "account.loan.principal"
                )

                HStack {
                    Text("Period")
                    if let badge = Self.tenureBadge(months: draft.parsedLoanTenure) {
                        Text(badge)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("60", text: $draft.loanTenureText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(maxWidth: 72)
                        .accessibilityIdentifier("account.loan.tenure")
                    Text("mo").foregroundStyle(.secondary)
                }
                .onChange(of: draft.loanTenureText) { _, _ in
                    if let months = draft.parsedLoanTenure, draft.paidInstallments > months {
                        draft.paidInstallments = months
                    }
                }

                HStack {
                    Text("Annual interest rate")
                    Spacer()
                    TextField("4.20", text: $draft.loanRateText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(maxWidth: 80)
                        .accessibilityIdentifier("account.loan.rate")
                    Text("%").foregroundStyle(.secondary)
                }

                if let preview = draft.previewLoanSummary {
                    LabeledContent("Calculated instalment") {
                        Text(MoneyInput.display(preview.calculatedMonthlyPayment, currency: draft.account.currencyCode))
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    LabeledContent("Total repayable") {
                        Text(MoneyInput.display(preview.totalRepayable, currency: draft.account.currencyCode))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle("Override bank instalment", isOn: $draft.overrideMonthlyPayment)
                    .accessibilityIdentifier("account.loan.overridePayment")
                if draft.overrideMonthlyPayment {
                    CalculatorAmountRow(
                        title: "Monthly instalment",
                        currency: draft.account.currencyCode,
                        amountText: $draft.monthlyPaymentText,
                        placeholder: "0.00",
                        allowZero: false,
                        allowEmpty: true,
                        identifier: "account.loan.monthlyPayment"
                    )
                }

                Stepper("Instalments already paid: \(draft.paidInstallments)", value: $draft.paidInstallments, in: 0...max(1, draft.parsedLoanTenure ?? 600))
                    .accessibilityIdentifier("account.loan.paid")

                if draft.loanMethod == .reducingBalance && draft.loanInterestAccrual != .off {
                    CalendarDatePickerRow(title: "Start date", selection: $draft.loanStartDate)
                        .onChange(of: draft.loanStartDate) { _, newValue in
                            if !draft.hasChosenLoanBillingDay {
                                draft.loanBillingDay = AccountDraft.dayBefore(newValue)
                            }
                        }
                } else {
                    Toggle("Set start date", isOn: $draft.hasLoanStartDate)
                    if draft.hasLoanStartDate {
                        CalendarDatePickerRow(title: "Start date", selection: $draft.loanStartDate)
                    }
                }

                if draft.loanMethod == .reducingBalance {
                    Picker("Auto-interest", selection: $draft.loanInterestAccrual) {
                        ForEach(LoanInterestAccrual.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .accessibilityIdentifier("account.loan.accrual")
                    .onChange(of: draft.loanInterestAccrual) { oldValue, newValue in
                        if oldValue == .off, newValue != .off {
                            draft.applyDefaultAccrualSetup()
                        }
                    }

                    if draft.loanInterestAccrual != .off {
                        Picker("Billing day", selection: billingDayBinding) {
                            ForEach(1...31, id: \.self) { day in
                                Text(day == 31 ? "Day 31 (Month end)" : "Day \(day)").tag(day)
                            }
                        }
                        .accessibilityIdentifier("account.loan.billingDay")
                    }
                }
            }
        } header: {
            Text("Loan & mortgage tracking")
        } footer: {
            loanFooter
        }
        .listRowBackground(BroColor.card)
    }

    private var billingDayBinding: Binding<Int> {
        Binding(
            get: { draft.loanBillingDay },
            set: { day in
                draft.loanBillingDay = day
                draft.hasChosenLoanBillingDay = true
            }
        )
    }

    static func tenureBadge(months: Int?) -> String? {
        guard let months, months >= 12 else { return nil }
        let years = months / 12
        let rest = months % 12
        return rest == 0 ? "(\(years) yr)" : "(\(years) yr \(rest) mo)"
    }

    @ViewBuilder
    private var loanFooter: some View {
        if draft.loanMethod != .simple {
            if draft.parsedLoanTenure == nil {
                Text("Enter a loan period between 1 and 600 months.")
                    .foregroundStyle(BroColor.statusNegative)
            } else if !draft.loanPrincipalIsValid {
                Text(draft.loanPrincipalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? "Enter a positive original loan amount to calculate instalments."
                     : "Enter a positive loan amount within the supported range.")
                    .foregroundStyle(draft.loanPrincipalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Color.secondary : BroColor.statusNegative)
            } else if draft.parsedLoanRate == nil {
                Text("Enter an annual interest rate between 0% and 100%.")
                    .foregroundStyle(BroColor.statusNegative)
            } else if !draft.monthlyOverrideIsValid {
                Text("Enter a positive monthly instalment within the supported range.")
                    .foregroundStyle(BroColor.statusNegative)
            } else {
                switch draft.loanMethod {
                case .simple:
                    EmptyView()
                case .reducingBalance:
                    switch draft.loanInterestAccrual {
                    case .off:
                        Text("Calculates monthly interest on remaining principal. You can update the rate anytime (e.g. OPR changes) or sync directly to your bank statement balance.")
                    case .dailyRest:
                        Text("Interest accrues every day on the outstanding balance (rate ÷ 365) and is added to the loan on the billing day. Payments reduce the balance the day they are recorded. Accrual runs from the start date or your last Sync Balance.")
                    case .monthlyRest:
                        Text("Interest is charged once a month on the outstanding balance (rate ÷ 12) and added to the loan on the billing day. Accrual runs from the start date or your last Sync Balance.")
                    }
                case .flatRate:
                    Text("Calculates fixed flat interest and Rule of 78 principal/interest allocation for legacy hire-purchase car loans.")
                }
            }
        } else {
            Text("Tracks remaining balance only. Switch to Reducing balance (mortgages & 2026+ MY car loans) or Flat rate (legacy Rule of 78 car loans) for interest breakdown.")
        }
    }

    // MARK: - Transfer-as-Expense Section

    private var transferExpenseSection: some View {
        Section {
            Toggle("Count transfers in as expense", isOn: $draft.account.countTransfersAsExpense)
                .accessibilityIdentifier("account.transferAsExpense")
                .onChange(of: draft.account.countTransfersAsExpense) { _, enabled in
                    guard enabled, draft.account.transferExpenseCategory == nil else { return }
                    draft.transferExpenseCategory = defaultEnabledExpenseCategory(for: draft.account.kind)
                }
            if draft.account.countTransfersAsExpense {
                Picker("Expense category", selection: $draft.transferExpenseCategory) {
                    ForEach(expenseCategoryChoices, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .accessibilityIdentifier("account.transferExpenseCategory")
            }
        } header: {
            Text("Transfer-Expense")
        } footer: {
            Text("When enabled, transfers from everyday accounts into \(draft.account.name.isEmpty ? "this account" : draft.account.name) count toward Home spending, Insights, and matching budgets.")
        }
        .listRowBackground(BroColor.card)
    }

    private var openingLabel: String {
        draft.account.kind.isLiability ? "Opening amount owed" : "Opening balance"
    }
}
