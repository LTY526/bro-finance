import Domain
import Foundation
import SwiftUI

struct ExpenseView: View {
    @Environment(AppModel.self) private var model
    let purchase: Purchase?
    var initialDate: Date = .now
    var onSaved: ((Date) -> Void)?

    var body: some View {
        if let account = model.ledger.accounts.first {
            ExpenseForm(purchase: purchase ?? Purchase(
                title: "", category: ExpenseCategory.names[0], accountID: account.id,
                total: 0, date: initialDate
            ), editing: purchase != nil, onSaved: onSaved)
        }
    }
}

private struct ExpenseForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var purchase: Purchase
    @State private var amount: String
    @State private var split: SplitDraft
    @State private var showingSplit = false
    @State private var saveError: String?
    @State private var saved = false
    @FocusState private var focus: Field?
    private enum Field: Hashable { case amount, title }
    let editing: Bool
    let onSaved: ((Date) -> Void)?

    init(purchase: Purchase, editing: Bool, onSaved: ((Date) -> Void)?) {
        _purchase = State(initialValue: purchase)
        _amount = State(initialValue: editing ? MoneyInput.edit(purchase.total) : "")
        _split = State(initialValue: SplitDraft(purchase: purchase))
        self.editing = editing
        self.onSaved = onSaved
    }

    private var locked: Bool { !purchase.repayments.isEmpty }

    private var entry: Purchase? {
        var copy = purchase
        if !locked {
            guard let total = MoneyInput.parse(amount), total > 0 else { return nil }
            copy.total = total
        }
        if copy.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            copy.title = copy.category
        }
        return copy
    }

    var body: some View {
        let candidate = entry
        let preview = candidate.map { bill in Result { try split.applying(to: bill) } }
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.currencyCode)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        TextField("0", text: $amount)
                            .keyboardType(.decimalPad)
                            .font(.largeTitle.bold().monospacedDigit())
                            .focused($focus, equals: .amount)
                            .accessibilityLabel("Amount in \(model.currencyCode)")
                            .accessibilityIdentifier("expense.amount")
                            .disabled(locked)
                        if focus == .amount {
                            KeyboardDismissButton { focus = nil }
                        }
                    }
                    .padding(.vertical, 8)
                    TextField("Title (optional)", text: $purchase.title)
                        .submitLabel(.done)
                        .onSubmit { focus = nil }
                        .focused($focus, equals: .title)
                        .accessibilityIdentifier("expense.title")
                } footer: {
                    if candidate == nil && !amount.isEmpty {
                        Text("Enter an amount above zero with up to two decimal places.")
                    }
                }
                .listRowBackground(Color.financeCard)

                Section {
                    AccountPicker(title: "Paid with", selection: $purchase.accountID)
                        .accessibilityIdentifier("expense.account")
                        .disabled(locked)
                    Picker("Category", selection: $purchase.category) {
                        ForEach(ExpenseCategory.names, id: \.self) { category in
                            Label(category, systemImage: ExpenseCategory.icon(for: category)).tag(category)
                        }
                    }
                    .accessibilityIdentifier("expense.category")
                    DatePicker("Date", selection: $purchase.date, displayedComponents: .date)
                        .accessibilityIdentifier("expense.date")
                        .disabled(locked)
                } footer: {
                    if locked {
                        let names = purchase.shares.filter { share in
                            purchase.repayments.contains { $0.shareID == share.id }
                        }.map(\.name).formatted()
                        Text("Undo repayments from \(names) to change the amount, account, date or split.")
                    }
                }
                .listRowBackground(Color.financeCard)

                Section {
                    Button {
                        focus = nil
                        showingSplit = true
                    } label: {
                        Label(split.friends.isEmpty ? "Split this bill" : "Edit split", systemImage: "person.2")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.registry)
                    .disabled(locked || candidate == nil)
                    .accessibilityIdentifier("expense.split")
                    if !split.friends.isEmpty { Text(split.people).font(.headline) }
                    switch preview {
                    case .success(let bill):
                        SplitTotals(purchase: bill, prefix: "expense")
                    case .failure(let error):
                        Text(error.localizedDescription).foregroundStyle(.red)
                    case nil:
                        EmptyView()
                    }
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing ? "Edit expense" : "Add expense")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("expense.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !saved, case .success(let bill) = preview else { return }
                        do {
                            try model.savePurchase(bill)
                            saved = true
                            onSaved?(bill.date)
                            dismiss()
                        } catch {
                            saveError = error.localizedDescription
                        }
                    }
                    .disabled(saved || (try? preview?.get()) == nil)
                    .accessibilityIdentifier("expense.save")
                }
            }
            .sheet(isPresented: $showingSplit) {
                if let candidate {
                    SplitBillSheet(purchase: candidate, split: $split)
                }
            }
            .alert("Couldn’t save expense", isPresented: Binding(
                get: { saveError != nil }, set: { if !$0 { saveError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }
}

struct SplitTotals: View {
    @Environment(AppModel.self) private var model
    let purchase: Purchase
    let prefix: String

    var body: some View {
        LabeledContent("Your share", value: model.money(purchase.personalShare))
            .accessibilityIdentifier("\(prefix).personal")
        LabeledContent("Owed to you", value: model.money(purchase.outstanding))
            .accessibilityIdentifier("\(prefix).owed")
    }
}
