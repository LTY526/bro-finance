import Domain
import SwiftUI

struct BudgetDraft: Identifiable {
    let original: Budget?
    let scopes: [String?]
    var id: UUID { budget.id }
    var budget: Budget
    var amount: String

    init?(ledger: Ledger, editing original: Budget? = nil, hideBalances: Bool) {
        let used = Set(ledger.budgets.filter { $0.id != original?.id }.map { $0.category?.lowercased() })
        let parents = ledger.categories.filter { $0.kind == .expense }.map(\.name)
        scopes = ([nil] + parents).filter { !used.contains($0?.lowercased()) }
        guard let first = scopes.first else { return nil }
        self.original = original
        budget = original ?? Budget(category: first, limit: 0)
        if let original {
            budget.category = parents.first { $0.lowercased() == original.category?.lowercased() }
        }
        amount = hideBalances ? "" : original.map { MoneyInput.edit($0.limit) } ?? ""
    }
}

struct BudgetEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool
    @State var draft: BudgetDraft
    @State private var confirmingDelete = false
    @State private var error: String?

    private var limit: Int64? {
        if privacy.hideBalances, draft.amount.isEmpty { return draft.original?.limit }
        guard let cents = MoneyInput.parse(draft.amount), Budget.allowedLimits.contains(cents) else { return nil }
        return cents
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Scope", selection: $draft.budget.category) {
                        ForEach(draft.scopes, id: \.self) { category in
                            Label(category ?? "Overall monthly", systemImage: category.map {
                                CategoryCatalog.icon(for: $0, in: model.ledger, kind: .expense)
                            } ?? "scope")
                            .tag(category)
                        }
                    }
                    .accessibilityIdentifier("budget.scope")
                } footer: {
                    Text("This limit applies every financial month. Category limits include all subcategories.")
                }
                .listRowBackground(Color.financeCard)

                Section {
                    HStack {
                        Text(model.currencyCode)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Group {
                            if privacy.hideBalances {
                                SecureField(privacy.mask(""), text: $draft.amount)
                                    .accessibilityValue(privacy.accessibilityAmount(""))
                            } else {
                                TextField(MoneyInput.edit(0), text: $draft.amount)
                            }
                        }
                        .keyboardType(.decimalPad)
                        .font(.title2.weight(.semibold).monospacedDigit())
                        .focused($typing)
                        .accessibilityLabel("Monthly limit")
                        .accessibilityIdentifier("budget.limit")
                        if typing { KeyboardDismissButton { typing = false } }
                    }
                } header: {
                    Text("Monthly limit")
                } footer: {
                    if !draft.amount.isEmpty && limit == nil {
                        Text("Enter a positive limit with up to two decimal places.")
                            .foregroundStyle(.red)
                    } else if privacy.hideBalances && draft.original != nil {
                        Text("Leave this field blank to keep the hidden limit.")
                    }
                }
                .listRowBackground(Color.financeCard)

                if draft.original != nil {
                    Section {
                        Button("Delete budget", role: .destructive) {
                            confirmingDelete = true
                        }
                        .accessibilityIdentifier("budget.delete")
                    }
                    .listRowBackground(Color.financeCard)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle(draft.original == nil ? "Add budget" : "Edit budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("budget.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let limit else { return }
                        draft.budget.limit = limit
                        apply { try model.saveBudget(draft.budget) }
                    }
                    .disabled(limit == nil)
                    .accessibilityIdentifier("budget.save")
                }
            }
            .alert("Delete this budget?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    apply { try model.deleteBudget(id: draft.id) }
                }
                .accessibilityIdentifier("budget.deleteConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the monthly limit and keeps your transactions.")
            }
            .alert("Couldn’t update budget", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }

    private func apply(_ change: () throws -> Void) {
        do {
            try change()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
