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
                    ContentUnavailableView("Repayment unavailable", systemImage: "receipt")
                }
            }
            .navigationTitle("Record repayment")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("repayment.cancel")
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

private struct RepaymentForm: View {
    private enum FocusField {
        case amount, credited, rate
    }

    let purchase: Purchase
    let share: Share

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: FocusField?
    @State private var paymentID = UUID()
    @State private var amount: String
    @State private var accountID: UUID
    @State private var date = Date.now
    @State private var settleRemaining = false
    @State private var conversion = FXConversion(rate: 1.0)
    @State private var creditedText = ""
    @State private var rateText = ""
    @State private var saved = false
    @State private var saveError: String?

    private var purchaseCurrency: String { model.accountCurrency(purchase.accountID) }
    private var receivingCurrency: String { model.accountCurrency(accountID) }
    private var isCrossCurrency: Bool { receivingCurrency != purchaseCurrency }

    init(purchase: Purchase, share: Share, accountID: UUID) {
        self.purchase = purchase
        self.share = share
        _amount = State(initialValue: MoneyInput.edit(purchase.remaining(for: share.id)))
        _accountID = State(initialValue: accountID)
    }

    private var amountBinding: Binding<String> {
        Binding(
            get: { amount },
            set: { newValue in
                amount = newValue
                if isCrossCurrency {
                    if let sourceCents = MoneyInput.parse(newValue),
                       sourceCents > 0,
                       let converted = conversion.converted(sourceCents) {
                        creditedText = MoneyInput.edit(converted)
                    } else {
                        creditedText = ""
                    }
                }
            }
        )
    }

    private var creditedBinding: Binding<String> {
        Binding(
            get: { creditedText },
            set: { newValue in
                creditedText = newValue
                if let sourceCents = MoneyInput.parse(amount), sourceCents > 0,
                   let creditedCents = MoneyInput.parse(newValue), creditedCents > 0 {
                    conversion.setConverted(creditedCents, for: sourceCents)
                    rateText = RateFormat.edit(conversion.rate)
                }
            }
        )
    }

    private var rateBinding: Binding<String> {
        Binding(
            get: { rateText },
            set: { newValue in
                rateText = newValue
                if let newRate = RateFormat.parse(newValue) {
                    conversion.setRate(newRate)
                    if let sourceCents = MoneyInput.parse(amount), sourceCents > 0,
                       let converted = conversion.converted(sourceCents) {
                        creditedText = MoneyInput.edit(converted)
                    }
                }
            }
        )
    }

    private func resetConversionForCurrency() {
        guard isCrossCurrency else {
            conversion = FXConversion(rate: 1.0)
            creditedText = ""
            rateText = ""
            return
        }
        let defaultRate = model.ledger.rate(from: purchaseCurrency, to: receivingCurrency)
        conversion = FXConversion(rate: defaultRate)
        rateText = RateFormat.edit(defaultRate)
        if let sourceCents = MoneyInput.parse(amount), sourceCents > 0,
           let converted = conversion.converted(sourceCents) {
            creditedText = MoneyInput.edit(converted)
        } else {
            creditedText = ""
        }
    }

    var body: some View {
        let remaining = purchase.remaining(for: share.id)
        let cents = MoneyInput.parse(amount)
        let amountValid = cents.map { $0 > 0 && $0 <= 1_000_000_000_000 } ?? false
        let creditedCents = isCrossCurrency ? MoneyInput.parse(creditedText) : nil
        let parsedRate = isCrossCurrency ? RateFormat.parse(rateText) : nil
        let creditedValid = creditedCents.map { $0 > 0 && $0 <= 1_000_000_000_000 } ?? false
        let conversionValid = !isCrossCurrency || (creditedValid && parsedRate != nil && conversion.rate.isFinite && conversion.rate > 0)
        let valid = amountValid && conversionValid
        let isPartial = cents.map { $0 > 0 && $0 < remaining } ?? false
        Form {
            Section {
                TransactionRow(
                    title: Text(share.name),
                    subtitle: Text("\(purchase.title) · \(purchase.date, style: .date)"),
                    amount: Text(model.money(remaining, currency: purchaseCurrency)),
                    systemImage: "person"
                )
            } header: {
                Text("Owed to you")
            }
            .listRowBackground(Color.financeCard)

            Section {
                HStack(alignment: .firstTextBaseline) {
                    Text(purchaseCurrency)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    TextField("0", text: amountBinding)
                        .keyboardType(.decimalPad)
                        .font(.largeTitle.bold().monospacedDigit())
                        .focused($focusedField, equals: .amount)
                        .accessibilityLabel("Amount received in \(purchaseCurrency)")
                        .accessibilityIdentifier("repayment.amount")
                    if focusedField == .amount { KeyboardDismissButton { focusedField = nil } }
                }
                .padding(.vertical, 8)
                if let cents, cents > 0, cents < remaining {
                    Toggle("Settle remaining (\(model.money(remaining - cents, currency: purchaseCurrency)))", isOn: $settleRemaining)
                        .tint(Color.financeAccent)
                        .accessibilityIdentifier("repayment.settleRemaining")
                }
                AccountPicker(title: "Received in", selection: $accountID)
                    .accessibilityIdentifier("repayment.account")
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .accessibilityIdentifier("repayment.date")
            } header: {
                Text("Amount received")
            } footer: {
                if !amountValid {
                    if remaining == 0 && (cents ?? 0) == 0 {
                        Text("This share is paid in full.")
                    } else {
                        Text("Enter an amount above zero with up to two decimal places.")
                    }
                } else if let cents, cents > remaining {
                    Text("Includes \(model.money(cents - remaining, currency: purchaseCurrency)) extra (reduces your cost on this bill).")
                        .foregroundStyle(Color.financeAccent)
                }
            }
            .listRowBackground(Color.financeCard)

            if isCrossCurrency {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text(receivingCurrency)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        TextField(MoneyInput.edit(0), text: creditedBinding)
                            .keyboardType(.decimalPad)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .focused($focusedField, equals: .credited)
                            .accessibilityLabel("Credited amount in \(receivingCurrency)")
                            .accessibilityIdentifier("repayment.creditedAmount")
                        if focusedField == .credited { KeyboardDismissButton { focusedField = nil } }
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text("1 \(purchaseCurrency) =")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        TextField(
                            RateFormat.edit(model.ledger.rate(from: purchaseCurrency, to: receivingCurrency)),
                            text: rateBinding
                        )
                        .keyboardType(.decimalPad)
                        .font(.body.weight(.semibold).monospacedDigit())
                        .focused($focusedField, equals: .rate)
                        .accessibilityLabel("Exchange rate")
                        .accessibilityIdentifier("repayment.exchangeRate")
                        Text(receivingCurrency)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if focusedField == .rate { KeyboardDismissButton { focusedField = nil } }
                    }
                } header: {
                    Text("Conversion")
                } footer: {
                    if !conversionValid {
                        Text("Enter a positive credited amount and exchange rate.")
                            .foregroundStyle(.red)
                    } else if let creditedCents {
                        Text("\(model.money(creditedCents, currency: receivingCurrency)) will be added to \(model.accountName(accountID)).")
                    }
                }
                .listRowBackground(Color.financeCard)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            resetConversionForCurrency()
        }
        .onChange(of: accountID) { _, _ in
            resetConversionForCurrency()
        }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard !saved, valid, let cents else { return }
                    let repayment = Repayment(
                        id: paymentID,
                        shareID: share.id,
                        accountID: accountID,
                        amount: cents,
                        date: date,
                        creditedAmount: isCrossCurrency ? creditedCents : nil,
                        exchangeRate: isCrossCurrency ? conversion.rate : nil
                    )
                    do {
                        try model.record(repayment, for: purchase.id, settleShare: isPartial && settleRemaining)
                        saved = true
                        dismiss()
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
                .disabled(saved || !valid)
                .accessibilityIdentifier("repayment.save")
            }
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
}
