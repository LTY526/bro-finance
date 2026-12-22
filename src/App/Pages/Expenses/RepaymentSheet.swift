import Domain
import Foundation
import SwiftUI

struct RepaymentSheet: View {
    let purchaseID: UUID
    let shareID: UUID

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let purchase = model.ledger.purchases.first(where: { $0.id == purchaseID }),
                   let share = purchase.shares.first(where: { $0.id == shareID }),
                   let account = model.ledger.activeAccounts.first(where: { $0.kind == .bank })
                       ?? model.ledger.activeAccounts.first {
                    RepaymentForm(purchase: purchase, share: share, accountID: account.id)
                } else {
                    VStack(spacing: 0) {
                        EditorialSheetHeader(
                            title: "Record repayment",
                            cancelIdentifier: "repayment.cancel",
                            confirmTitle: "Save",
                            confirmEnabled: false,
                            confirmIdentifier: "repayment.save",
                            onCancel: { dismiss() },
                            onConfirm: {}
                        )
                        .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                        .padding(.top, 12)
                        .padding(.bottom, 8)
                        ContentUnavailableView("Repayment unavailable", systemImage: "receipt")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .background(Color.financePaper)
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .withStyleDebugOverlay()
        .interactiveDismissDisabled()
    }
}

private struct RepaymentForm: View {
    private enum TrayMode: Hashable {
        case amount
        case account
        case date
        case conversion

        var title: String {
            switch self {
            case .amount: "Repayment Amount"
            case .account: "Received in"
            case .date: "Date"
            case .conversion: "FX Conversion"
            }
        }
    }

    private struct FormValidation {
        let remaining: Int64
        let cents: Int64?
        let amountValid: Bool
        let creditedCents: Int64?
        let conversionValid: Bool
        let isPartial: Bool

        var valid: Bool { amountValid && conversionValid }
    }

    let purchase: Purchase
    let share: Share

    @Environment(AppModel.self) private var model
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.registryTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dismiss) private var dismiss

    @State private var paymentID = UUID()
    @State private var calculator: CalculatorEngine
    @State private var accountID: UUID
    @State private var date = Date.now
    @State private var settleRemaining = false
    @State private var conversion = FXConversion(rate: 1.0)
    @State private var activeTray: TrayMode? = .amount
    @State private var editingFXRate = false
    @State private var fxAmountEngine = CalculatorEngine()
    @State private var fxRateInput = FXRateInput()
    @State private var saved = false
    @State private var saveError: String?

    private var purchaseCurrency: String { model.accountCurrency(purchase.accountID) }
    private var receivingCurrency: String { model.accountCurrency(accountID) }
    private var isCrossCurrency: Bool { receivingCurrency != purchaseCurrency }
    private var defaultRate: Double { model.ledger.rate(from: purchaseCurrency, to: receivingCurrency) }

    init(purchase: Purchase, share: Share, accountID: UUID) {
        self.purchase = purchase
        self.share = share
        let remaining = purchase.remaining(for: share.id)
        _calculator = State(initialValue: CalculatorEngine(initialCents: remaining))
        _accountID = State(initialValue: accountID)
    }

    private var traySequence: [TrayMode] {
        isCrossCurrency ? [.amount, .account, .conversion, .date] : [.amount, .account, .date]
    }

    private var validation: FormValidation {
        let remaining = purchase.remaining(for: share.id)
        let cents = calculator.evaluatedCents
        let amountValid = cents.map { $0 > 0 && $0 <= CalculatorEngine.maxMoneyCents } ?? false
        let creditedCents = isCrossCurrency ? cents.flatMap { conversion.converted($0) } : nil
        let creditedValid = creditedCents.map { $0 > 0 && $0 <= CalculatorEngine.maxMoneyCents } ?? false
        let conversionValid = !isCrossCurrency || (creditedValid && conversion.rate.isFinite && conversion.rate > 0)
        let isPartial = cents.map { $0 > 0 && $0 < remaining } ?? false
        return FormValidation(
            remaining: remaining,
            cents: cents,
            amountValid: amountValid,
            creditedCents: creditedCents,
            conversionValid: conversionValid,
            isPartial: isPartial
        )
    }

    private func resetConversionForCurrency() {
        editingFXRate = false
        guard isCrossCurrency else {
            conversion = FXConversion(rate: 1.0)
            if activeTray == .conversion { activeTray = .date }
            return
        }
        conversion = FXConversion(rate: defaultRate)
        prepareFXInput()
    }

    private func prepareFXInput() {
        let converted = conversion.converted(calculator.evaluatedCents ?? 0) ?? 0
        fxAmountEngine = CalculatorEngine(initialCents: converted)
        fxRateInput = FXRateInput()
    }

    var body: some View {
        let state = validation

        VStack(spacing: 0) {
            EditorialSheetHeader(
                title: "Record repayment",
                cancelIdentifier: "repayment.cancel",
                confirmTitle: "Save",
                confirmEnabled: !saved && state.valid,
                confirmIdentifier: "repayment.save",
                onCancel: { dismiss() },
                onConfirm: { recordRepayment() }
            )
            .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .background(Color.financePaper)

            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    friendPill(remaining: state.remaining)
                        .padding(.top, 10)

                    amountHero(
                        remaining: state.remaining,
                        cents: state.cents,
                        amountValid: state.amountValid
                    )

                    if let cents = state.cents, cents > 0, cents < state.remaining {
                        settleRemainingCard(remaining: state.remaining, cents: cents)
                    }

                    if isCrossCurrency {
                        fxPillCard(
                            creditedCents: state.creditedCents,
                            conversionValid: state.conversionValid
                        )
                    }

                    receivedInPill

                    dateChipsRow
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.bottom, EditorialLayoutMetrics.sectionSpacing)
            }
            .scrollIndicators(.hidden)
            .background(Color.financePaper)

            if let activeTray {
                bottomTray(for: activeTray)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color.financePaper)
        .onAppear {
            resetConversionForCurrency()
            TrayHaptics.shared.prepare()
        }
        .onChange(of: accountID) { _, _ in
            resetConversionForCurrency()
        }
        .alert("Couldn’t record repayment", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    // MARK: - Save

    private func recordRepayment() {
        let state = validation
        guard !saved, state.valid, let cents = state.cents else { return }
        let repayment = Repayment(
            id: paymentID,
            shareID: share.id,
            accountID: accountID,
            amount: cents,
            date: date,
            creditedAmount: isCrossCurrency ? state.creditedCents : nil,
            exchangeRate: isCrossCurrency ? conversion.rate : nil
        )
        do {
            try model.record(repayment, for: purchase.id, settleShare: state.isPartial && settleRemaining)
            saved = true
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    // MARK: - Editorial Hero & Controls

    private func friendPill(remaining: Int64) -> some View {
        let trimmedName = share.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let initial = trimmedName.first.map { String($0).uppercased() } ?? "?"

        return HStack(spacing: 8) {
            Text(initial)
                .font(.caption2.weight(.bold))
                .foregroundStyle(theme.onAccent)
                .frame(width: 22, height: 22)
                .background(Color.financeAccent, in: Circle())
                .accessibilityHidden(true)

            Text(share.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Text("·")
                .foregroundStyle(.tertiary)

            Text(remaining > 0 ? "Pending \(MoneyInput.symbolDisplay(remaining, currency: purchaseCurrency))" : "Paid in full")
                .font(.caption.weight(.medium))
                .foregroundStyle(remaining > 0 ? .secondary : Color.financeAccent)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.financeCard, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func amountHero(remaining: Int64, cents: Int64?, amountValid: Bool) -> some View {
        VStack(spacing: 8) {
            Button {
                TrayHaptics.shared.selection()
                withAnimation(.snappy(duration: 0.2)) {
                    activeTray = .amount
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("+\(MoneyInput.heroSymbol(for: purchaseCurrency))")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(Color.financeAccent.opacity(0.85))
                    Text(calculator.displayText)
                        .font(.system(size: 46, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(heroAmountColor(amountValid: amountValid))
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                    if activeTray == .amount {
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(Color.financeAccent)
                            .frame(width: 2.5, height: 36)
                            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 3 }
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Amount received in \(purchaseCurrency)")
            .accessibilityValue(calculator.displayText)
            .accessibilityIdentifier("repayment.amount")

            heroSubtitle(remaining: remaining, cents: cents, amountValid: amountValid)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
    }

    private func heroAmountColor(amountValid: Bool) -> Color {
        if calculator.isEmpty { return .secondary }
        return amountValid ? Color.financeAccent : .red
    }

    @ViewBuilder
    private func heroSubtitle(remaining: Int64, cents: Int64?, amountValid: Bool) -> some View {
        if !amountValid {
            if remaining == 0 && (cents ?? 0) == 0 {
                Text("This share is paid in full.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Enter an amount above zero.")
                    .foregroundStyle(.secondary)
            }
        } else if let cents, cents > remaining {
            Text("Includes \(MoneyInput.symbolDisplay(cents - remaining, currency: purchaseCurrency)) extra · reduces your cost")
                .foregroundStyle(Color.financeAccent)
        } else if let cents, cents < remaining {
            Text("\(purchase.title) · \(MoneyInput.symbolDisplay(remaining - cents, currency: purchaseCurrency)) remaining")
                .foregroundStyle(.secondary)
        } else {
            Text("\(purchase.title) · Marks share Paid in full")
                .foregroundStyle(.secondary)
        }
    }

    private func settleRemainingCard(remaining: Int64, cents: Int64) -> some View {
        Toggle(isOn: $settleRemaining) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Settle remaining")
                    .font(.subheadline.weight(.semibold))
                Text("Waive \(MoneyInput.symbolDisplay(remaining - cents, currency: purchaseCurrency)) and mark share settled")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .tint(Color.financeAccent)
        .accessibilityIdentifier("repayment.settleRemaining")
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .registrySurface()
    }

    private func fxPillCard(creditedCents: Int64?, conversionValid: Bool) -> some View {
        let isActive = activeTray == .conversion
        return Button {
            TrayHaptics.shared.selection()
            calculator.press(.equals)
            editingFXRate = false
            prepareFXInput()
            withAnimation(.snappy(duration: 0.2)) {
                activeTray = .conversion
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                VStack(alignment: .leading, spacing: 2) {
                    if let creditedCents, conversionValid {
                        Text("Credits \(model.money(creditedCents, currency: receivingCurrency)) to \(model.accountName(accountID))")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                    } else {
                        Text("Enter a positive credited amount and rate")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    Text("1 \(purchaseCurrency) = \(RateFormat.edit(conversion.rate)) \(receivingCurrency)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Text("Edit FX")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.financeCard, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isActive ? Color.financeAccent : Color.primary.opacity(0.08), lineWidth: isActive ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("repayment.fx")
    }

    private var receivedInPill: some View {
        let account = model.ledger.accounts.first(where: { $0.id == accountID })
        let isActive = activeTray == .account
        return Button {
            TrayHaptics.shared.selection()
            withAnimation(.snappy(duration: 0.2)) {
                activeTray = .account
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: account?.kind.icon ?? "building.columns.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .frame(width: 34, height: 34)
                    .background(Color.financeAccent.opacity(0.14), in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                    Text("Received in")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(account?.name ?? "Select account") · \(receivingCurrency)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.financeCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(isActive ? Color.financeAccent : Color.primary.opacity(0.08), lineWidth: isActive ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("repayment.account")
    }

    private var dateChipsRow: some View {
        let isToday = calendar.isDateInToday(date)
        let isYesterday = calendar.isDateInYesterday(date)
        let isCustomSelected = (!isToday && !isYesterday) || activeTray == .date
        let todayShort = shortDate(Date.now)
        let customLabel = (!isToday && !isYesterday)
            ? shortDate(date)
            : "Custom..."

        return HStack(spacing: 8) {
            dateChip(
                title: "Today · \(todayShort)",
                isSelected: isToday && activeTray != .date,
                id: "repayment.date.today"
            ) {
                date = .now
                if activeTray == .date {
                    withAnimation(.snappy(duration: 0.2)) {
                        activeTray = .amount
                    }
                }
            }

            dateChip(
                title: "Yesterday",
                isSelected: isYesterday && activeTray != .date,
                id: "repayment.date.yesterday"
            ) {
                if let yesterday = calendar.date(byAdding: .day, value: -1, to: .now) {
                    date = yesterday
                }
                if activeTray == .date {
                    withAnimation(.snappy(duration: 0.2)) {
                        activeTray = .amount
                    }
                }
            }

            dateChip(
                title: customLabel,
                isSelected: isCustomSelected,
                id: "repayment.date"
            ) {
                withAnimation(.snappy(duration: 0.2)) {
                    activeTray = .date
                }
            }
        }
    }

    private func dateChip(title: String, isSelected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            TrayHaptics.shared.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isSelected ? Color.financeAccent : .secondary)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(
                    Capsule().fill(isSelected ? Color.financeAccent.opacity(0.14) : Color.financeCard)
                )
                .overlay(
                    Capsule().stroke(
                        isSelected ? Color.financeAccent : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1.5 : 1
                    )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    // MARK: - Shared Bottom Trays (Reusing v0.2.0 CalculatorTrayView / TrayHeaderBar / CalculatorKeypadView)

    @ViewBuilder
    private func bottomTray(for mode: TrayMode) -> some View {
        let isNative = styleDebug.isNativeTransactionUI
        switch mode {
        case .amount:
            CalculatorTrayView(
                title: mode.title,
                calculator: $calculator,
                canStepPrevious: canStep(-1),
                canStepNext: canStep(1),
                identifierPrefix: "repayment.tray",
                onPrevious: { step(-1) },
                onNext: { step(1) },
                onClose: {
                    withAnimation(.snappy(duration: 0.2)) {
                        activeTray = nil
                    }
                },
                onConfirm: {
                    if canStep(1) {
                        step(1)
                    } else {
                        withAnimation(.snappy(duration: 0.2)) {
                            activeTray = nil
                        }
                    }
                }
            )
        case .account:
            repaymentTrayContainer(mode: mode, isNative: isNative) {
                repaymentAccountGrid
                    .frame(height: styleDebug.trayHeight)
            }
        case .date:
            repaymentTrayContainer(
                mode: mode,
                isNative: isNative,
                onToday: { date = .now },
                todayIdentifier: "repayment.tray.today"
            ) {
                MoneyManagerCalendarView(
                    selection: $date,
                    showsHeader: false,
                    todayIdentifier: "repayment.tray.today"
                )
                .frame(height: styleDebug.trayHeight)
            }
        case .conversion:
            repaymentTrayContainer(
                mode: mode,
                isNative: isNative,
                badgeHint: isNative && editingFXRate ? "Rate · ." : nil
            ) {
                repaymentFXTrayBody
                    .frame(height: styleDebug.trayHeight)
            }
        }
    }

    private func repaymentTrayContainer<Content: View>(
        mode: TrayMode,
        isNative: Bool,
        badgeHint: String? = nil,
        onToday: (() -> Void)? = nil,
        todayIdentifier: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            if isNative {
                Capsule()
                    .fill(Color.secondary.opacity(0.32))
                    .frame(width: 36, height: 4)
                    .padding(.top, 7)
                    .padding(.bottom, 2)
            } else {
                Divider()
            }
            TrayHeaderBar(
                title: mode.title,
                badgeHint: badgeHint,
                canStepPrevious: canStep(-1),
                canStepNext: canStep(1),
                identifierPrefix: "repayment.tray",
                onPrevious: { step(-1) },
                onNext: { step(1) },
                onClose: {
                    withAnimation(.snappy(duration: 0.2)) {
                        activeTray = nil
                    }
                },
                onToday: onToday,
                todayIdentifier: todayIdentifier
            )
            if !isNative {
                Divider()
            }
            content()
        }
        .background {
            if isNative {
                UnevenRoundedRectangle(
                    topLeadingRadius: 24,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 24,
                    style: .continuous
                )
                .fill(Color.financeCard)
                .shadow(color: .black.opacity(0.14), radius: 18, y: -4)
                .ignoresSafeArea(edges: .bottom)
            } else {
                Color.financeCard
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }

    private var repaymentAccountGrid: some View {
        let isNative = styleDebug.isNativeTransactionUI
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)
        return ScrollView {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(model.ledger.activeAccounts) { account in
                    let selected = account.id == accountID
                    Button {
                        TrayHaptics.shared.selection()
                        accountID = account.id
                        let nextIsCrossCurrency = model.accountCurrency(account.id) != purchaseCurrency
                        if nextIsCrossCurrency {
                            calculator.press(.equals)
                            editingFXRate = false
                        }
                        withAnimation(.snappy(duration: 0.2)) {
                            activeTray = nextIsCrossCurrency ? .conversion : .date
                        }
                    } label: {
                        if isNative {
                            VStack(spacing: 5) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? Color.financeAccent : Color.financeCard)
                                        .frame(width: 30, height: 30)
                                    Image(systemName: account.kind.icon)
                                        .font(.footnote.weight(.semibold))
                                        .foregroundStyle(selected ? theme.onAccent : Color.secondary)
                                }
                                Text(account.name)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Text(model.ledger.currency(for: account))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 72)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .fill(selected ? Color.financeAccent.opacity(0.13) : Color.financePaper)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .stroke(selected ? Color.financeAccent : Color.clear, lineWidth: 1.5)
                            )
                        } else {
                            VStack(spacing: 5) {
                                Image(systemName: account.kind.icon)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(selected ? Color.financeAccent : Color.secondary)
                                Text(account.name)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Text(model.ledger.currency(for: account))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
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
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("repayment.account.\(account.name)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, isNative ? 8 : 12)
            .padding(.bottom, styleDebug.trayBottomPadding)
        }
    }

    private var repaymentFXTrayBody: some View {
        let source = calculator.evaluatedCents ?? 0
        let converted = conversion.converted(source) ?? 0
        return VStack(spacing: 0) {
            HStack {
                VStack(spacing: 0) {
                    fxFieldRow(
                        title: "Credited Amount",
                        value: "\(receivingCurrency) \(MoneyInput.edit(converted))",
                        isRate: false
                    )
                    fxFieldRow(
                        title: "Exchange Rate",
                        value: fxRateInput.text ?? RateFormat.edit(conversion.rate),
                        isRate: true
                    )
                }
                Button {
                    TrayHaptics.shared.selection()
                    conversion.setRate(defaultRate)
                    prepareFXInput()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Reset rate")
                .accessibilityIdentifier("repayment.fx.reset")
            }
            .padding(.horizontal, 10)

            CalculatorKeypadView(
                calculator: $fxAmountEngine,
                confirmLabel: "Next",
                onConfirm: {
                    withAnimation(.snappy(duration: 0.2)) {
                        activeTray = .date
                    }
                },
                fxKey: { key in
                    if editingFXRate {
                        let rate = fxRateInput.press(key, currentRate: conversion.rate)
                        conversion.setRate(rate)
                    } else if source > 0, key != .decimal {
                        fxAmountEngine.press(key)
                        conversion.setConverted(fxAmountEngine.evaluatedCents ?? 0, for: source)
                    }
                },
                fxAllowsDecimal: editingFXRate
            )
        }
        .onAppear { prepareFXInput() }
    }

    private func fxFieldRow(title: String, value: String, isRate: Bool) -> some View {
        Button {
            TrayHaptics.shared.selection()
            editingFXRate = isRate
            prepareFXInput()
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(value).bold().monospacedDigit()
            }
            .font(.subheadline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(editingFXRate == isRate ? Color.financeAccent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(editingFXRate == isRate ? .isSelected : [])
        .accessibilityIdentifier(isRate ? "repayment.exchangeRate" : "repayment.creditedAmount")
    }

    // MARK: - Tray Navigation

    private func shortDate(_ value: Date) -> String {
        EditorialDateFormat.dayMonth(value, calendar: calendar, locale: locale, timeZone: timeZone)
    }

    private func canStep(_ delta: Int) -> Bool {
        guard let current = activeTray, let index = traySequence.firstIndex(of: current) else { return false }
        return traySequence.indices.contains(index + delta)
    }

    private func step(_ delta: Int) {
        guard let current = activeTray, let index = traySequence.firstIndex(of: current) else { return }
        let targetIndex = index + delta
        guard traySequence.indices.contains(targetIndex) else { return }
        let target = traySequence[targetIndex]
        if target == .conversion {
            calculator.press(.equals)
            editingFXRate = false
            prepareFXInput()
        }
        withAnimation(.snappy(duration: 0.2)) {
            activeTray = target
        }
    }
}
