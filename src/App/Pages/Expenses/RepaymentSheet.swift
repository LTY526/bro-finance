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
                   let account = model.ledger.accounts.first(where: { $0.kind == .bank }) ?? model.ledger.accounts.first {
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
    let purchase: Purchase
    private var currency: String { model.accountCurrency(purchase.accountID) }
    let share: Share

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var paymentID = UUID()
    @State private var amount: String
    @State private var accountID: UUID
    @State private var date = Date.now
    @State private var settleRemaining = false
    @State private var saved = false
    @State private var saveError: String?

    init(purchase: Purchase, share: Share, accountID: UUID) {
        self.purchase = purchase
        self.share = share
        _amount = State(initialValue: MoneyInput.edit(purchase.remaining(for: share.id)))
        _accountID = State(initialValue: accountID)
    }

    var body: some View {
        let remaining = purchase.remaining(for: share.id)
        let cents = MoneyInput.parse(amount)
        let valid = cents.map { $0 > 0 && $0 <= 1_000_000_000_000 } ?? false
        let isPartial = cents.map { $0 > 0 && $0 < remaining } ?? false
        Form {
            Section {
                TransactionRow(
                    title: Text(share.name),
                    subtitle: Text("\(purchase.title) · \(purchase.date, style: .date)"),
                    amount: Text(model.money(remaining, currency: currency)),
                    systemImage: "person"
                )
            } header: {
                Text("Owed to you")
            }
            .listRowBackground(Color.financeCard)

            Section {
                HStack(alignment: .firstTextBaseline) {
                    Text(currency)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    TextField("0", text: $amount)
                        .keyboardType(.decimalPad)
                        .font(.largeTitle.bold().monospacedDigit())
                        .focused($focused)
                        .accessibilityLabel("Amount received in \(currency)")
                        .accessibilityIdentifier("repayment.amount")
                    if focused { KeyboardDismissButton { focused = false } }
                }
                .padding(.vertical, 8)
                if let cents, cents > 0, cents < remaining {
                    Toggle("Settle remaining (\(model.money(remaining - cents, currency: currency)))", isOn: $settleRemaining)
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
                if !valid {
                    if remaining == 0 && (cents ?? 0) == 0 {
                        Text("This share is paid in full.")
                    } else {
                        Text("Enter an amount above zero with up to two decimal places.")
                    }
                } else if let cents, cents > remaining {
                    Text("Includes \(model.money(cents - remaining, currency: currency)) extra (reduces your cost on this bill).")
                        .foregroundStyle(Color.financeAccent)
                }
            }
            .listRowBackground(Color.financeCard)
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    guard !saved, valid, let cents else { return }
                    let repayment = Repayment(
                        id: paymentID, shareID: share.id, accountID: accountID,
                        amount: cents, date: date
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
