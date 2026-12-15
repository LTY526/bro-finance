import Domain
import Foundation
import SwiftUI

struct AccountDraft {
    var account: Account
    var opening: String
    var institution: String
    var last4: String
    var hasOpenedAt: Bool
    var openedAt: Date

    init(_ existing: Account?, defaultCurrency: String = "USD") {
        account = existing ?? Account(name: "", kind: .bank, currencyCode: defaultCurrency)
        institution = account.institution ?? ""
        last4 = account.last4 ?? ""
        hasOpenedAt = account.openedAt != nil
        openedAt = account.openedAt ?? .now
        let cents = account.openingBalance
        opening = cents == 0 ? "" : MoneyInput.edit(account.kind.isLiability ? -cents : cents)
    }

    var amount: Int64? { MoneyInput.parse(opening.isEmpty ? "0" : opening) }

    var result: Account? {
        var edited = account
        edited.name = edited.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !edited.name.isEmpty, let amount else { return nil }
        edited.institution = institution
        edited.last4 = last4
        edited.openedAt = hasOpenedAt ? openedAt : nil
        edited.openingBalance = edited.kind.isLiability ? -amount : amount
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
    @FocusState private var typingAmount: Bool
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

    private var isKindLocked: Bool {
        hasInvestmentValuations
    }

    private var selectableKinds: [AccountKind] {
        hasReservedSavings ? AccountKind.allCases.filter(\.isLiquid) : AccountKind.allCases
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
                } footer: {
                    if hasInvestmentValuations && isCurrencyLocked {
                        Text("Type and currency are locked while this account has investment valuations.")
                    } else if hasInvestmentValuations {
                        Text("Type is locked while this account has investment valuations.")
                    } else if hasReservedSavings && isCurrencyLocked {
                        Text("Account type is limited to liquid accounts while funds are reserved in savings goals. Currency is locked while this account has activity.")
                    } else if hasReservedSavings {
                        Text("Account type is limited to liquid accounts while funds are reserved in savings goals.")
                    } else if isCurrencyLocked {
                        Text("Currency is locked while this account has transactions, repayments, schedules, savings goals or investment valuations.")
                    }
                }
                .listRowBackground(Color.financeCard)

                Section {
                    HStack(alignment: .firstTextBaseline) {
                        Text(draft.account.currencyCode).foregroundStyle(.secondary)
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
                        DatePicker("Opening date", selection: $draft.openedAt, displayedComponents: .date)
                            .accessibilityIdentifier("account.openedAt")
                    }
                } header: {
                    Text("Optional details")
                } footer: {
                    Text("Optional opening date anchors when this account’s opening balance enters balance history.")
                }
                .listRowBackground(Color.financeCard)

                Section {
                    Toggle("Show in Apple Shortcuts", isOn: $draft.account.displayAtShortcut)
                        .accessibilityIdentifier("account.displayAtShortcut")
                } header: {
                    Text("Shortcuts")
                } footer: {
                    Text("Allow Siri, Apple Shortcuts, and the Action Button to log transactions or check this account.")
                }
                .listRowBackground(Color.financeCard)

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
                    .listRowBackground(Color.financeCard)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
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
        draft.account.kind.isLiability ? "Opening amount owed" : "Opening balance"
    }
}
