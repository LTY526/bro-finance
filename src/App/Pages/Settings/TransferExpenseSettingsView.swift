import Domain
import SwiftUI

struct TransferExpenseSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var errorMessage: String?

    private static let eligibleKinds: [AccountKind] = [.savings, .investment, .loan]

    var body: some View {
        let eligible = model.ledger.activeAccounts.filter { $0.kind.supportsTransferAsExpense }
        List {
            Section {
                Text("Transfers from regular accounts (Cash, Bank, Wallet, Credit Card) into selected accounts count as expenses in Home, Insights, and matching category budgets. Transfers back out count as income.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))

            if eligible.isEmpty {
                ContentUnavailableView(
                    "No eligible accounts",
                    systemImage: "arrow.left.arrow.right.circle",
                    description: Text("Add a Savings, Investment, or Loan account to enable Transfer-Expense tracking.")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(Self.eligibleKinds, id: \.self) { kind in
                    let group = eligible.filter { $0.kind == kind }
                    if !group.isEmpty {
                        Section(Self.sectionTitle(for: kind)) {
                            ForEach(group) { account in
                                accountRow(for: account)
                            }
                        }
                        .listRowBackground(Color.financeCard)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Transfer-Expense")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t update setting", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    @ViewBuilder
    private func accountRow(for account: Account) -> some View {
        let choices = expenseCategoryChoices(for: account)
        let selectedCategory = choices.first {
            $0.caseInsensitiveCompare(account.effectiveTransferExpenseCategory) == .orderedSame
        } ?? account.effectiveTransferExpenseCategory

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.name)
                        .font(.body.weight(.medium))
                    if account.countTransfersAsExpense {
                        Text("Category: \(selectedCategory)")
                            .font(.caption)
                            .foregroundStyle(Color.financeAccent)
                    }
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { account.countTransfersAsExpense },
                    set: { enabled in
                        do {
                            try model.setAccountTransferAsExpense(enabled, id: account.id)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                ))
                .labelsHidden()
                .accessibilityLabel("Count transfers to \(account.name) as expense")
                .accessibilityIdentifier("transferExpense.\(account.name)")
            }

            if account.countTransfersAsExpense {
                Picker("Expense category", selection: Binding(
                    get: { selectedCategory },
                    set: { category in
                        do {
                            try model.setAccountTransferAsExpense(true, category: category, id: account.id)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                )) {
                    ForEach(choices, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .pickerStyle(.menu)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("transferExpense.category.\(account.name)")
            }
        }
        .padding(.vertical, 2)
    }

    private func expenseCategoryChoices(for account: Account) -> [String] {
        var result = CategoryCatalog.groups(for: .expense, in: model.ledger)
            .filter { !$0.isDisabled }
            .map(\.name)
        let current = account.effectiveTransferExpenseCategory
        if !result.contains(where: { $0.caseInsensitiveCompare(current) == .orderedSame }) {
            result.insert(current, at: 0)
        }
        return result
    }

    private static func sectionTitle(for kind: AccountKind) -> String {
        switch kind {
        case .bank: "Banks"
        case .wallet: "Wallets"
        case .cash: "Cash"
        case .savings: "Savings"
        case .investment: "Investments"
        case .creditCard: "Credit Cards"
        case .loan: "Loans"
        }
    }
}
