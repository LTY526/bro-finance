import Domain
import Foundation
import SwiftUI

struct AccountDraft {
    var account: Account
    var opening: String

    init(_ existing: Account?) {
        account = existing ?? Account(name: "", kind: .bank)
        let cents = account.openingBalance
        opening = cents == 0 ? "" : MoneyInput.edit(account.kind == .creditCard ? -cents : cents)
    }

    var amount: Int64? { MoneyInput.parse(opening.isEmpty ? "0" : opening) }

    var result: Account? {
        var edited = account
        edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !edited.name.isEmpty, let amount else { return nil }
        edited.openingBalance = edited.kind == .creditCard ? -amount : amount
        return edited
    }
}

struct AccountEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AccountDraft
    @State private var errorMessage: String?
    @FocusState private var typingAmount: Bool
    private let isNew: Bool

    init(account: Account?) {
        isNew = account == nil
        _draft = State(initialValue: AccountDraft(account))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Account name", text: $draft.account.name)
                        .accessibilityIdentifier("account.name")
                    Picker("Type", selection: $draft.account.kind) {
                        ForEach(AccountKind.allCases, id: \.self) { kind in
                            Label(kind.title, systemImage: kind.icon).tag(kind)
                        }
                    }
                    .accessibilityIdentifier("account.type")
                }
                .listRowBackground(Color.financeCard)

                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.currencyCode).foregroundStyle(.secondary)
                        TextField(MoneyInput.edit(0), text: $draft.opening)
                            .keyboardType(.decimalPad)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .focused($typingAmount)
                            .accessibilityLabel(openingLabel)
                            .accessibilityIdentifier("account.opening")
                        if typingAmount { KeyboardDismissButton { typingAmount = false } }
                    }
                } header: {
                    Text(openingLabel)
                } footer: {
                    if draft.amount == nil {
                        Text("Enter a positive amount or zero with up to two decimal places.")
                            .foregroundStyle(.red)
                    } else {
                        Text("Enter the amount before any purchases or repayments recorded here.")
                    }
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle(isNew ? "Add account" : "Edit account")
            .navigationBarTitleDisplayMode(.inline)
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
                            errorMessage = error.localizedDescription
                        }
                    }
                    .disabled(draft.result == nil)
                    .accessibilityIdentifier("account.save")
                }
            }
            .alert("Couldn’t save account", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }

    private var openingLabel: String {
        draft.account.kind == .creditCard ? "Opening amount owed" : "Opening balance"
    }
}
