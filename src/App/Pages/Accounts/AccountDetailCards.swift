import Domain
import Foundation
import SwiftUI

// MARK: - Group Reorder Sheet

struct AccountGroupOrderSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var order: [AccountKind]
    @State private var errorMessage: String?

    init(currentOrder: [AccountKind]) {
        _order = State(initialValue: Ledger.normalizedGroupOrder(currentOrder))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(order, id: \.self) { kind in
                        HStack(spacing: 12) {
                            Image(systemName: kind.icon)
                                .foregroundStyle(Color.financeAccent)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(kind.pluralTitle)
                                .font(.body.weight(.medium))
                            Spacer()
                            let count = model.ledger.activeAccounts.count { $0.kind == kind }
                            if count > 0 {
                                Text("\(count)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(Color.financePaper, in: Capsule())
                            }
                        }
                    }
                    .onMove { offsets, destination in
                        order.move(fromOffsets: offsets, toOffset: destination)
                    }
                } footer: {
                    Text("Drag to rearrange the order of account type sections on your Accounts screen.")
                }
                .listRowBackground(Color.financeCard)
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle("Reorder groups")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        do {
                            try model.reorderAccountGroups(order)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .fontWeight(.semibold)
                    .accessibilityIdentifier("accounts.groupOrder.save")
                }
            }
            .alert("Couldn’t save group order", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(Color.financeAccent)
    }
}

// MARK: - Credit Card Segmented Limit Bar

struct CreditCardLimitBar: View {
    @Environment(\.colorScheme) private var scheme
    let usedFraction: Double
    let heldFraction: Double
    let height: CGFloat

    private var usedColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    var body: some View {
        let safeUsed = usedFraction.isFinite ? max(0, min(1, usedFraction)) : 0
        let safeHeld = heldFraction.isFinite ? max(0, min(1 - safeUsed, heldFraction)) : 0
        GeometryReader { geo in
            let w = geo.size.width
            let gap: CGFloat = (safeUsed > 0 && safeHeld > 0) ? 1 : 0
            let usedW = max(0, min(w, w * safeUsed))
            let heldW = max(0, min(w - usedW - gap, w * safeHeld))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.secondary.opacity(0.16))
                HStack(spacing: usedW > 0 && heldW > 0 ? 1 : 0) {
                    if usedW > 0 {
                        Rectangle()
                            .fill(usedColor)
                            .frame(width: usedW)
                    }
                    if heldW > 0 {
                        Rectangle()
                            .fill(Color.orange)
                            .frame(width: heldW)
                    }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Credit Card Detail Section Card

struct CreditCardDetailCard: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.colorScheme) private var scheme
    let account: Account
    let status: CreditCardStatus
    let onConfigure: () -> Void

    private var usedColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let limit = status.creditLimit {
                HStack(alignment: .firstTextBaseline) {
                    Text("Credit limit")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    privacy.amountText(MoneyInput.display(limit, currency: account.currencyCode))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                }
                .accessibilityElement(children: .combine)

                CreditCardLimitBar(
                    usedFraction: status.usedFraction,
                    heldFraction: status.heldFraction,
                    height: 8
                )

                HStack(spacing: 12) {
                    ccMetric(
                        title: "Used",
                        value: MoneyInput.display(status.usedCents, currency: account.currencyCode),
                        dotColor: usedColor
                    )
                    ccMetric(
                        title: "Installments",
                        value: MoneyInput.display(status.heldInstallmentsCents, currency: account.currencyCode),
                        dotColor: .orange
                    )
                    if let avail = status.availableLimitCents {
                        ccMetric(
                            title: "Available",
                            value: MoneyInput.display(avail, currency: account.currencyCode),
                            dotColor: avail < 0 ? usedColor : Color.financeAccent
                        )
                    }
                }
            } else if status.heldInstallmentsCents > 0 {
                HStack {
                    Label("Held by pending installments", systemImage: "calendar.badge.clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    privacy.amountText(MoneyInput.display(status.heldInstallmentsCents, currency: account.currencyCode))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                }
                .accessibilityElement(children: .combine)

                Button("Set credit limit & billing cycle") { onConfigure() }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
            } else {
                let hasCycle = status.nextStatementDate != nil || status.nextDueDate != nil
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasCycle ? "Credit limit" : "Credit card cycle & limit")
                            .font(.subheadline.weight(.medium))
                        Text(hasCycle
                             ? "Set a credit limit to track available credit and utilization."
                             : "Set your limit, statement day, and due date to track available credit.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Set up") { onConfigure() }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.bordered)
                        .tint(Color.financeAccent)
                        .controlSize(.small)
                }
            }

            if status.nextStatementDate != nil || status.nextDueDate != nil {
                Divider()
                HStack(spacing: 16) {
                    if let stmt = status.nextStatementDate {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Next statement")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text(stmt.formatted(date: .abbreviated, time: .omitted))
                                .font(.footnote.weight(.semibold))
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if let due = status.nextDueDate {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Next due date")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text(due.formatted(date: .abbreviated, time: .omitted))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color.financeAccent)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Spacer()
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.cc.card")
    }

    private func ccMetric(title: String, value: String, dotColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            privacy.amountText(value)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Transfer-as-Expense Badge

struct TransferAsExpenseBadge: View {
    let category: String
    let onConfigure: () -> Void

    var body: some View {
        Button {
            onConfigure()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.left.arrow.right.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(Color.financeAccent)
                    .accessibilityHidden(true)
                Text("Transfers in count as \(category)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("account.transferExpense.badge")
    }
}

// MARK: - Loan Detail Section Card

struct LoanDetailCard: View {
    @Environment(PrivacyLock.self) private var privacy
    let account: Account
    let summary: LoanSummary
    let onUpdateRate: () -> Void
    let onSyncBalance: () -> Void
    let onConfigure: () -> Void

    private var methodBadge: String {
        switch summary.method {
        case .simple:
            return "Simple loan"
        case .reducingBalance:
            if let label = summary.accrualState?.accrual.shortLabel {
                return String(format: "Reducing · \(label) · %.2f%% p.a.", summary.currentAnnualRate)
            }
            return String(format: "Reducing · %.2f%% p.a.", summary.currentAnnualRate)
        case .flatRate:
            return String(format: "Flat (Rule of 78) · %.2f%%", summary.currentAnnualRate)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(methodBadge)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.financeAccent.opacity(0.14), in: Capsule())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                if let synced = account.loanConfig?.lastSyncedAt {
                    Text("Synced \(synced.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            if summary.method != .simple {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: summary.progressFraction)
                        .tint(Color.financeAccent)
                    HStack {
                        Text("\(Int((summary.progressFraction * 100).rounded()))% paid off")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if summary.estimatedRemainingMonths > 0 {
                            Text("~\(summary.estimatedRemainingMonths) mo left")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Divider()

                HStack(spacing: 12) {
                    loanMetric(
                        title: "Monthly",
                        value: MoneyInput.display(summary.scheduledMonthlyPayment, currency: account.currencyCode)
                    )
                    loanMetric(
                        title: "Next principal",
                        value: MoneyInput.display(summary.nextPaymentPrincipal, currency: account.currencyCode),
                        tint: Color.financeAccent
                    )
                    loanMetric(
                        title: "Next interest",
                        value: MoneyInput.display(summary.nextPaymentInterest, currency: account.currencyCode),
                        tint: .orange
                    )
                }

                if let accrual = summary.accrualState {
                    accrualBreakdown(accrual)
                }

                if let payoff = summary.estimatedPayoffDate {
                    HStack {
                        Text("Est. payoff")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(payoff.formatted(.dateTime.month(.abbreviated).year()))
                            .font(.caption.weight(.semibold))
                    }
                    .accessibilityElement(children: .combine)
                } else if summary.remainingPrincipal > 0,
                          summary.scheduledMonthlyPayment <= summary.nextPaymentInterest {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .accessibilityHidden(true)
                        Text("Monthly payment does not cover monthly interest.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
            } else {
                Text("Add loan tenure and interest rate (Reducing balance or Flat rate) to see monthly principal vs interest breakdown.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if account.countTransfersAsExpense {
                Divider()
                TransferAsExpenseBadge(category: account.effectiveTransferExpenseCategory, onConfigure: onConfigure)
            }

            Divider()

            HStack(spacing: 10) {
                Button {
                    onSyncBalance()
                } label: {
                    Label("Sync Balance", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Color.financeAccent)
                .controlSize(.small)
                .accessibilityIdentifier("loan.syncBalance")

                if summary.method != .simple {
                    Button {
                        onUpdateRate()
                    } label: {
                        Label("Update Rate", systemImage: "percent")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("loan.updateRate")
                } else {
                    Button {
                        onConfigure()
                    } label: {
                        Label("Configure Loan", systemImage: "slider.horizontal.3")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("loan.configure")
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("account.loan.card")
    }

    @ViewBuilder
    private func accrualBreakdown(_ accrual: LoanAccrualState) -> some View {
        let billed = MoneyInput.display(accrual.billedPrincipalCents, currency: account.currencyCode)
        let unbilled = MoneyInput.display(accrual.unbilledInterestCents, currency: account.currencyCode)
        VStack(alignment: .leading, spacing: 4) {
            if accrual.unbilledDays > 0 {
                privacy.amountText("Billed \(billed) · Accrued (\(accrual.unbilledDays)d) +\(unbilled)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(
                        "Billed \(privacy.accessibilityAmount(billed)), accrued \(accrual.unbilledDays) days plus \(privacy.accessibilityAmount(unbilled))"
                    )
            } else {
                privacy.amountText("Billed \(billed)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel("Billed \(privacy.accessibilityAmount(billed))")
            }
            if let nextBill = accrual.nextBillingDate {
                HStack {
                    Text("Next interest bill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(nextBill.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption.weight(.semibold))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .accessibilityIdentifier("account.loan.accrual.breakdown")
    }

    private func loanMetric(title: String, value: String, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            privacy.amountText(value)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Loan Balance Sync Sheet

struct LoanBalanceSyncSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.dismiss) private var dismiss
    let account: Account
    let currentRemainingCents: Int64
    @State private var calculator = CalculatorEngine(allowsZero: true)
    @State private var revealing = true
    @State private var didPrefill = false
    @State private var didEdit = false
    @State private var errorMessage: String?

    init(account: Account, currentRemainingCents: Int64) {
        self.account = account
        self.currentRemainingCents = currentRemainingCents
    }

    private var parsedBalance: Int64? {
        if !revealing && !didEdit { return nil }
        if calculator.isEmpty { return 0 }
        guard let parsed = calculator.evaluatedCentsAllowingZero,
              (0...Ledger.maxMoneyCents).contains(parsed) else {
            return nil
        }
        return parsed
    }

    var body: some View {
        let formattedTracked = MoneyInput.display(currentRemainingCents, currency: account.currencyCode)
        let isInvalid = !calculator.isEmpty && calculator.evaluatedCentsAllowingZero == nil
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 14) {
                        Text("Remaining balance from bank statement")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.top, 18)

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(MoneyInput.heroSymbol(for: account.currencyCode))
                                .font(.title2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(revealing ? calculator.displayText : "••••")
                                .font(.system(size: 42, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(isInvalid ? Color.red : .primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.45)
                                .accessibilityLabel(revealing ? "\(account.currencyCode) \(calculator.displayText)" : "Hidden balance")
                                .accessibilityIdentifier("loan.sync.amount")
                            if privacy.hideBalances {
                                Button(
                                    revealing ? "Hide balance" : "Show balance",
                                    systemImage: revealing ? "eye.slash" : "eye"
                                ) {
                                    revealing.toggle()
                                    if revealing && !didEdit && calculator.isEmpty {
                                        calculator = CalculatorEngine(initialCents: currentRemainingCents, allowsZero: true)
                                    }
                                }
                                .labelStyle(.iconOnly)
                                .frame(width: 38, height: 38)
                            }
                        }
                        .padding(.horizontal, 16)

                        Text("Current tracked balance: \(privacy.mask(formattedTracked)). Syncing posts a dated balance adjustment so your tracked principal matches your banking app without altering earlier history.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .accessibilityLabel("Current tracked balance: \(privacy.accessibilityAmount(formattedTracked)). Syncing posts a dated balance adjustment so your tracked principal matches your banking app without altering earlier history.")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 16)
                }

                Divider()
                CalculatorKeypadView(calculator: $calculator) {
                    sync()
                }
                .frame(height: styleDebug.trayHeight)
                .background(Color.financeCard)
                .onChange(of: calculator.displayText) { _, _ in
                    if didPrefill {
                        didEdit = true
                        if !revealing { revealing = true }
                    }
                }
            }
            .background(Color.financePaper)
            .navigationTitle("Sync Loan Balance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sync") {
                        sync()
                    }
                    .fontWeight(.semibold)
                    .disabled(parsedBalance == nil)
                    .accessibilityIdentifier("loan.sync.save")
                }
            }
            .alert("Couldn’t sync balance", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear {
                guard !didPrefill else { return }
                revealing = !privacy.hideBalances
                if !privacy.hideBalances {
                    calculator = CalculatorEngine(initialCents: currentRemainingCents, allowsZero: true)
                }
                didPrefill = true
            }
        }
        .tint(Color.financeAccent)
    }

    private func sync() {
        guard let parsed = parsedBalance else {
            errorMessage = "Enter a valid non-negative balance."
            return
        }
        do {
            try model.syncLoanBalance(accountID: account.id, targetRemainingPrincipal: parsed)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Loan Rate Update Sheet

struct LoanRateUpdateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let account: Account
    @State private var rateText: String
    @State private var effectiveDate: Date = .now
    @State private var note: String = ""
    @State private var errorMessage: String?

    init(account: Account) {
        self.account = account
        let rate = account.loanConfig?.currentAnnualRate ?? 0
        _rateText = State(initialValue: rate > 0 ? Self.formatRate(rate) : "")
    }

    private static func formatRate(_ rate: Double) -> String {
        rate.formatted(.number.precision(.fractionLength(2...3)).grouping(.never))
    }

    private var parsedRate: Double? {
        let cleaned = rateText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let val = Double(cleaned), val.isFinite, (0.0...100.0).contains(val) else {
            return nil
        }
        return val
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("New annual rate")
                        Spacer()
                        TextField("4.20", text: $rateText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(maxWidth: 80)
                            .accessibilityIdentifier("loan.rate.value")
                        Text("%").foregroundStyle(.secondary)
                    }
                    CalendarDatePickerRow(title: "Effective date", selection: $effectiveDate)
                    TextField("Note (e.g. OPR revision)", text: $note)
                } footer: {
                    Text("Records a rate change in this loan’s history and updates future interest estimates.")
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle("Update Interest Rate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let val = parsedRate else {
                            errorMessage = "Enter an annual rate between 0% and 100%."
                            return
                        }
                        do {
                            try model.updateLoanRate(accountID: account.id, newRate: val, effectiveDate: effectiveDate, note: note)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(parsedRate == nil)
                    .accessibilityIdentifier("loan.rate.save")
                }
            }
            .alert("Couldn’t update rate", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(Color.financeAccent)
    }
}
