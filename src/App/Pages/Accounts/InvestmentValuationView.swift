import Application
import Domain
import Foundation
import SwiftUI

struct InvestmentValuationView: View {
    enum InputMode: String, CaseIterable, Hashable {
        case newValue = "New value"
        case returnPercent = "Return %"

        var accessibilitySuffix: String {
            switch self {
            case .newValue: "newValue"
            case .returnPercent: "returnPercent"
            }
        }
    }

    private enum ActiveField: Hashable {
        case date
        case amount
        case note

        static let sequence: [ActiveField] = [.date, .amount, .note]
    }

    private enum Resolution {
        case valid(newValueCents: Int64, gainCents: Int64, returnRate: Double?)
        case invalid(String)
    }

    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(StyleDebugStore.self) private var styleDebug
    @Environment(\.registryTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    @Namespace private var modeAnimation

    let account: Account
    let existing: InvestmentValuation?

    @State private var mode: InputMode = .newValue
    @State private var isNegativeReturn = false
    @State private var pickedDate: Date
    @State private var referenceNow: Date
    @State private var didModifyDate = false
    @State private var calculator: CalculatorEngine
    @State private var note: String
    @State private var activeField: ActiveField?
    @State private var didInitializeFocus = false
    @State private var confirmingDelete = false
    @State private var saveError: String?
    @State private var saved = false
    @FocusState private var noteFocused: Bool

    init(account: Account, existing: InvestmentValuation? = nil) {
        self.account = account
        self.existing = existing
        let now = Date.now
        _pickedDate = State(initialValue: existing?.date ?? now)
        _referenceNow = State(initialValue: now)
        _calculator = State(initialValue: CalculatorEngine(
            initialCents: existing?.valueCents,
            allowsZero: true
        ))
        _note = State(initialValue: existing?.note ?? "")
    }

    private var editing: Bool { existing != nil }

    private var positiveColor: Color {
        scheme == .dark ? .mint : Color(red: 0.06, green: 0.61, blue: 0.44)
    }

    private var negativeColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    private var effectiveDate: Date {
        if let existing, !didModifyDate {
            return existing.date
        }
        return InvestmentValuationTimestamp.resolve(
            pickedDay: pickedDate,
            now: referenceNow,
            calendar: calendar
        )
    }

    private var usesEndOfDayTimestamp: Bool {
        (!editing || didModifyDate) && !calendar.isDate(pickedDate, inSameDayAs: referenceNow)
    }

    private var balanceBefore: Int64 {
        model.investmentBalanceBefore(
            accountID: account.id,
            on: effectiveDate,
            excludingValuationID: existing?.id
        )
    }

    private var resolution: Resolution {
        switch mode {
        case .newValue:
            guard let valueCents = calculator.evaluatedCentsAllowingZero,
                  InvestmentValuation.allowedValues.contains(valueCents) else {
                return .invalid("Enter a valid valuation of zero or more.")
            }
            let diff = Int128(valueCents) - Int128(balanceBefore)
            let gainCents = Int64(clamping: diff)
            let rate: Double? = balanceBefore > 0 ? Double(diff) / Double(balanceBefore) : nil
            return .valid(newValueCents: valueCents, gainCents: gainCents, returnRate: rate)

        case .returnPercent:
            guard balanceBefore > 0 else {
                return .invalid("Balance before this date is zero or negative. Switch to New value mode to enter the value directly.")
            }
            guard let basisPoints = calculator.evaluatedCentsAllowingZero else {
                return .invalid("Enter a valid return percentage.")
            }
            let signedBps: Int64 = (isNegativeReturn && basisPoints > 0) ? -basisPoints : basisPoints
            var rawGain = Decimal(balanceBefore) * Decimal(signedBps) / Decimal(10_000)
            var roundedGain = Decimal()
            NSDecimalRound(&roundedGain, &rawGain, 0, .plain)
            guard !roundedGain.isNaN,
                  let gainCents = Int64(roundedGain.description) else {
                return .invalid("Return amount is out of range.")
            }
            let nextValue = Int128(balanceBefore) + Int128(gainCents)
            guard nextValue >= 0 else {
                return .invalid("New value cannot be negative. Reduce the loss percentage or switch to New value mode.")
            }
            guard nextValue <= Int128(InvestmentValuation.allowedValues.upperBound) else {
                return .invalid("New value exceeds the maximum allowed amount.")
            }
            let newValueCents = Int64(nextValue)
            let rate = Double(gainCents) / Double(balanceBefore)
            return .valid(newValueCents: newValueCents, gainCents: gainCents, returnRate: rate)
        }
    }

    private var canSave: Bool {
        if saved { return false }
        if case .valid = resolution { return true }
        return false
    }

    private var trayLabelWidth: CGFloat {
        max(74, CGFloat(styleDebug.fieldLabelSize) * 5)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                modeSwitcher
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 6)
                    .background(Color.financePaper)

                formContent
            }
            .background(Color.financePaper)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if noteFocused {
                    floatingKeyboardBar
                }
            }
            .navigationTitle(editing ? "Edit valuation" : "Update value")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("valuation.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveValuation() }
                        .disabled(!canSave)
                        .accessibilityIdentifier("valuation.save")
                }
            }
            .task {
                guard !didInitializeFocus else { return }
                didInitializeFocus = true
                if !editing {
                    activeField = .amount
                }
            }
            .onChange(of: noteFocused) { _, focused in
                if focused {
                    activeField = .note
                }
            }
            .alert("Delete valuation?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) { deleteValuation() }
                    .accessibilityIdentifier("valuation.deleteConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Deleting this valuation recalculates returns for subsequent updates.")
            }
            .alert("Couldn’t save valuation", isPresented: Binding(
                get: { saveError != nil },
                set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }

    // MARK: - Mode Switcher

    private var modeSwitcher: some View {
        HStack(spacing: 0) {
            ForEach(InputMode.allCases, id: \.self) { option in
                let selected = mode == option
                Button {
                    TrayHaptics.shared.selection()
                    withAnimation(.snappy(duration: 0.25)) {
                        switchMode(to: option)
                    }
                } label: {
                    Text(option.rawValue)
                        .font(.subheadline.bold())
                        .foregroundStyle(selected ? theme.onAccent : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if selected {
                                Capsule().fill(Color.financeAccent)
                                    .matchedGeometryEffect(id: "valuationMode", in: modeAnimation)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("valuation.mode.\(option.accessibilitySuffix)")
            }
        }
        .padding(4)
        .background(Color.financeCard, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("valuation.mode")
    }

    // MARK: - Form Body

    private var formContent: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    inputCard
                    previewCard
                    if case .invalid(let message) = resolution {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 4)
                            .accessibilityIdentifier("valuation.hint")
                    }
                    if usesEndOfDayTimestamp {
                        Text("Valuations on another day are timed at 23:59:59 so same-day transfers count toward the balance before this update.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }
                    if editing {
                        Button(role: .destructive) {
                            confirmingDelete = true
                        } label: {
                            Label("Delete valuation", systemImage: "trash")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.registryOutline)
                        .accessibilityIdentifier("valuation.delete")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 16)
            }
            .background(Color.financePaper)

            bottomTray
        }
        .background(Color.financePaper)
    }

    private var inputCard: some View {
        VStack(spacing: 0) {
            trayRow(label: "Date", field: .date, identifier: "valuation.field.date") {
                Text(formattedDate(effectiveDate))
                    .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }

            HStack(spacing: 8) {
                trayRow(
                    label: mode == .newValue ? "Value" : "Return",
                    field: .amount,
                    identifier: "valuation.field.amount",
                    showsDivider: false
                ) {
                    if mode == .newValue {
                        Text("\(account.currencyCode) \(calculator.displayText)")
                            .font(.system(size: styleDebug.amountValueSize, weight: .semibold).monospacedDigit())
                            .foregroundStyle(amountForegroundColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    } else {
                        Text("\(isNegativeReturn ? "−" : "+")\(calculator.displayText)%")
                            .font(.system(size: styleDebug.amountValueSize, weight: .semibold).monospacedDigit())
                            .foregroundStyle(amountForegroundColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                if mode == .returnPercent {
                    Button {
                        TrayHaptics.shared.selection()
                        isNegativeReturn.toggle()
                    } label: {
                        Text(isNegativeReturn ? "− Loss" : "+ Gain")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isNegativeReturn ? negativeColor : positiveColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                (isNegativeReturn ? negativeColor : positiveColor).opacity(0.14),
                                in: Capsule()
                            )
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isNegativeReturn ? "Loss, switch to gain" : "Gain, switch to loss")
                    .accessibilityIdentifier("valuation.returnSign")
                }
            }
            trayDivider(isActive: activeField == .amount)

            noteRow
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .registrySurface()
    }

    private var noteRow: some View {
        let isActive = activeField == .note || noteFocused
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Note")
                    .font(.system(size: styleDebug.fieldLabelSize, weight: .medium))
                    .foregroundStyle(isActive ? Color.financeAccent : .secondary)
                    .lineLimit(1)
                    .frame(width: trayLabelWidth, alignment: .leading)
                TextField("Optional note (e.g. Monthly statement)", text: $note)
                    .font(.system(size: styleDebug.fieldValueSize, weight: .medium))
                    .submitLabel(.done)
                    .onSubmit {
                        noteFocused = false
                        activeField = nil
                    }
                    .focused($noteFocused)
                    .accessibilityIdentifier("valuation.field.note")
            }
            .frame(minHeight: styleDebug.formRowHeight)
            Rectangle()
                .fill(isActive ? Color.financeAccent : Color.clear)
                .frame(height: isActive ? 2 : 0)
        }
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Live preview")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                previewMetric(
                    title: "Before",
                    value: privacy.amountText(MoneyInput.display(balanceBefore, currency: account.currencyCode)),
                    color: .primary
                )

                switch resolution {
                case .valid(let newValueCents, let gainCents, let returnRate):
                    previewMetric(
                        title: "Gain",
                        value: privacy.amountText(InvestmentFormat.signedMoney(gainCents, currency: account.currencyCode)),
                        color: gainCents > 0 ? positiveColor : (gainCents < 0 ? negativeColor : .secondary)
                    )
                    if mode == .newValue {
                        previewMetric(
                            title: "Return %",
                            value: Text(InvestmentFormat.signedPercent(returnRate)),
                            color: (returnRate ?? 0) > 0 ? positiveColor : ((returnRate ?? 0) < 0 ? negativeColor : .secondary)
                        )
                    } else {
                        previewMetric(
                            title: "New value",
                            value: privacy.amountText(MoneyInput.display(newValueCents, currency: account.currencyCode)),
                            color: .primary
                        )
                    }
                case .invalid:
                    previewMetric(title: "Gain", value: Text("—"), color: .secondary)
                    previewMetric(title: mode == .newValue ? "Return %" : "New value", value: Text("—"), color: .secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .registrySurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("valuation.preview")
    }

    private func previewMetric(title: String, value: Text, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            value
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Bottom Trays

    @ViewBuilder
    private var bottomTray: some View {
        switch activeField {
        case .amount:
            CalculatorTrayView(
                title: mode == .newValue ? "New value (\(account.currencyCode))" : "Return %",
                calculator: $calculator,
                canStepPrevious: canStep(-1),
                canStepNext: canStep(1),
                identifierPrefix: "valuation.tray",
                onPrevious: { step(-1) },
                onNext: { step(1) },
                onClose: closeTray,
                onConfirm: {
                    if canStep(1) {
                        step(1)
                    } else {
                        closeTray()
                    }
                }
            )
            .transition(.move(edge: .bottom).combined(with: .opacity))

        case .date:
            dateTray
                .transition(.move(edge: .bottom).combined(with: .opacity))

        case .note, nil:
            EmptyView()
        }
    }

    private var dateTray: some View {
        VStack(spacing: 0) {
            Divider()
            TrayHeaderBar(
                title: "Date",
                canStepPrevious: canStep(-1),
                canStepNext: canStep(1),
                identifierPrefix: "valuation.tray",
                onPrevious: { step(-1) },
                onNext: { step(1) },
                onClose: closeTray
            )
            Divider()
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    dateChip("Today", isSelected: calendar.isDate(pickedDate, inSameDayAs: referenceNow), id: "valuation.date.today") {
                        referenceNow = .now
                        pickedDate = referenceNow
                        didModifyDate = true
                    }
                    let isYesterday = calendar.date(byAdding: .day, value: -1, to: referenceNow)
                        .map { calendar.isDate(pickedDate, inSameDayAs: $0) } ?? false
                    dateChip("Yesterday", isSelected: isYesterday, id: "valuation.date.yesterday") {
                        if let yesterday = calendar.date(byAdding: .day, value: -1, to: referenceNow) {
                            pickedDate = yesterday
                            didModifyDate = true
                        }
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)

                DatePicker(
                    "Date",
                    selection: Binding(
                        get: { pickedDate },
                        set: { newValue in
                            pickedDate = newValue
                            didModifyDate = true
                        }
                    ),
                    displayedComponents: .date
                )
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity, maxHeight: max(120, styleDebug.trayHeight - 54 - styleDebug.trayBottomPadding))
                .clipped()
                .padding(.bottom, styleDebug.trayBottomPadding)
                .accessibilityIdentifier("valuation.date.picker")
            }
            .frame(height: styleDebug.trayHeight)
        }
        .background {
            Color.financeCard
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func dateChip(_ title: String, isSelected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button {
            TrayHaptics.shared.selection()
            action()
        } label: {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .foregroundStyle(isSelected ? theme.onAccent : Color.primary)
                .background(Capsule().fill(isSelected ? Color.financeAccent : Color.financePaper))
                .overlay(
                    Capsule().stroke(isSelected ? Color.financeAccent : Color.primary.opacity(0.1), lineWidth: 1)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private var floatingKeyboardBar: some View {
        let prevDisabled = !canStep(-1)
        let nextDisabled = !canStep(1)

        return HStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    TrayHaptics.shared.selection()
                    step(-1)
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

                Button {
                    TrayHaptics.shared.selection()
                    step(1)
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
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .glassEffect(.regular.interactive(), in: .capsule)

            Spacer()

            Button {
                TrayHaptics.shared.selection()
                closeTray()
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
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, styleDebug.keyboardBarGap)
    }

    // MARK: - Helpers

    private var amountForegroundColor: Color {
        switch resolution {
        case .valid: .primary
        case .invalid: .red
        }
    }

    private func trayRow<ValueContent: View>(
        label: String,
        field: ActiveField,
        identifier: String,
        showsDivider: Bool = true,
        @ViewBuilder value: () -> ValueContent
    ) -> some View {
        let isActive = activeField == field
        return Button {
            TrayHaptics.shared.selection()
            noteFocused = false
            withAnimation(.snappy(duration: 0.2)) {
                activeField = field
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
        .accessibilityIdentifier(identifier)
    }

    private func trayDivider(isActive: Bool) -> some View {
        Rectangle()
            .fill(isActive ? Color.financeAccent : Color.primary.opacity(0.1))
            .frame(height: isActive ? 2 : 1)
    }

    private func switchMode(to next: InputMode) {
        guard next != mode else { return }
        let wasUntouchedNewInput = calculator.isEmpty && !editing
        let current = resolution
        mode = next
        switch next {
        case .newValue:
            if wasUntouchedNewInput {
                calculator = CalculatorEngine(initialCents: nil, allowsZero: true)
            } else if case .valid(let newValueCents, _, _) = current {
                calculator = CalculatorEngine(initialCents: newValueCents, allowsZero: true)
            } else {
                calculator = CalculatorEngine(initialCents: max(0, balanceBefore), allowsZero: true)
            }
        case .returnPercent:
            if wasUntouchedNewInput {
                isNegativeReturn = false
                calculator = CalculatorEngine(initialCents: nil, allowsZero: true)
            } else if case .valid(_, _, let rate?) = current, rate.isFinite {
                isNegativeReturn = rate < 0
                let bps = Int64((abs(rate) * 10_000).rounded())
                calculator = CalculatorEngine(initialCents: min(bps, CalculatorEngine.maxMoneyCents), allowsZero: true)
            } else {
                isNegativeReturn = false
                calculator = CalculatorEngine(initialCents: nil, allowsZero: true)
            }
        }
    }

    private func canStep(_ delta: Int) -> Bool {
        guard let current = activeField,
              let index = ActiveField.sequence.firstIndex(of: current) else { return false }
        return ActiveField.sequence.indices.contains(index + delta)
    }

    private func step(_ delta: Int) {
        guard let current = activeField,
              let index = ActiveField.sequence.firstIndex(of: current) else { return }
        let targetIndex = index + delta
        guard ActiveField.sequence.indices.contains(targetIndex) else { return }
        let next = ActiveField.sequence[targetIndex]
        if next == .note {
            activeField = .note
            noteFocused = true
        } else {
            noteFocused = false
            withAnimation(.snappy(duration: 0.2)) {
                activeField = next
            }
        }
    }

    private func closeTray() {
        activeField = nil
        noteFocused = false
    }

    private func formattedDate(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()
        style.calendar = calendar
        style.locale = locale
        style.timeZone = timeZone
        return date.formatted(style)
    }

    private func saveValuation() {
        guard !saved, case .valid(let newValueCents, _, _) = resolution else { return }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let valuation: InvestmentValuation
        if var edited = existing {
            edited.valueCents = newValueCents
            edited.date = effectiveDate
            edited.note = trimmedNote
            valuation = edited
        } else {
            valuation = InvestmentValuation(
                accountID: account.id,
                valueCents: newValueCents,
                date: effectiveDate,
                note: trimmedNote,
                createdAt: .now
            )
        }
        do {
            try model.saveInvestmentValuation(valuation)
            saved = true
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func deleteValuation() {
        guard let existing else { return }
        do {
            try model.deleteInvestmentValuation(id: existing.id)
            dismiss()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
