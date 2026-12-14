import Application
import Domain
import Foundation
import SwiftUI

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false
    @State private var currencyError: String?

    var body: some View {
        let summary = AccountSummary(model.ledger)
        List {
            MetricCard(
                "Net balance",
                value: Text(summary.net.map(model.money) ?? "Out of range"),
                detail: Text("Card debt · \(summary.debt.map(model.money) ?? "Out of range")"),
                systemImage: "wallet.bifold.fill"
            )
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            Section("All accounts") {
                ForEach(summary.balances) { item in
                    NavigationLink {
                        AccountHistoryView(accountID: item.id)
                    } label: {
                        TransactionRow(
                            title: Text(item.account.name),
                            subtitle: Text(item.account.kind == .creditCard ? item.label : item.account.kind.title),
                            amount: Text(model.money(item.displayAmount)),
                            systemImage: item.account.kind.icon
                        )
                    }
                    .accessibilityIdentifier("accounts.\(item.account.name)")
                }
            }
            .listRowBackground(Color.financeCard)

            Section {
                if model.canChangeCurrency {
                    Picker("Currency", selection: Binding(
                        get: { model.currencyCode },
                        set: { code in
                            do { try model.changeCurrency(code) }
                            catch { currencyError = error.localizedDescription }
                        }
                    )) {
                        ForEach(Ledger.supportedCurrencies, id: \.self) { Text($0) }
                    }
                    .accessibilityIdentifier("accounts.currency")
                } else {
                    LabeledContent("Currency", value: model.currencyCode)
                }
            } footer: {
                Text(model.canChangeCurrency
                     ? "One currency applies to all accounts."
                     : "Currency is locked while you have purchases or nonzero opening balances.")
            }
            .listRowBackground(Color.financeCard)
        }
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 88, for: .scrollContent)
        .background(Color.financePaper)
        .overlay(alignment: .bottomTrailing) {
            FloatingAddButton(label: "Add account", identifier: "accounts.add") {
                adding = true
            }
            .padding(.trailing, 20)
            .padding(.bottom, 16)
        }
        .tint(Color.financeAccent)
        .navigationTitle("Accounts")
        .sheet(isPresented: $adding) { AccountEditor(account: nil) }
        .alert("Couldn’t change currency", isPresented: Binding(
            get: { currencyError != nil }, set: { if !$0 { currencyError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(currencyError ?? "")
        }
    }
}

private struct AccountHistoryView: View {
    let accountID: UUID
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var editing = false

    var body: some View {
        if let account = model.ledger.accounts.first(where: { $0.id == accountID }) {
            let summary = AccountBalance(account, in: model.ledger)
            let entries = AccountActivity.history(for: accountID, in: model.ledger, search: search)
            List {
                MetricCard(
                    "\(summary.label)", value: Text(model.money(summary.displayAmount)),
                    detail: Text(account.kind.title), systemImage: account.kind.icon
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section("Activity") {
                    if entries.isEmpty {
                        if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            ContentUnavailableView("No activity yet", systemImage: "list.bullet.rectangle",
                                description: Text("Purchases and repayments will appear here."))
                        } else {
                            ContentUnavailableView.search(text: search)
                        }
                    }
                    ForEach(entries.enumerated(), id: \.element.id) { index, entry in
                        NavigationLink {
                            PurchaseDetailView(purchaseID: entry.purchaseID)
                        } label: {
                            TransactionRow(
                                title: Text(entry.title), subtitle: Text(entry.subtitle),
                                amount: Text(entry.amount > 0 ? "+\(model.money(entry.amount))" : model.money(entry.amount)),
                                systemImage: entry.amount > 0 ? "arrow.down.left" : ExpenseCategory.icon(for: entry.category)
                            )
                            .registryTone(entry.amount > 0 ? .positive : .negative)
                        }
                        .accessibilityIdentifier("account.entry.\(index)")
                    }
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle(account.name)
            .searchable(text: $search, prompt: "Purchase, friend or category")
            .toolbar {
                Button("Edit") { editing = true }
                    .accessibilityIdentifier("account.edit")
            }
            .sheet(isPresented: $editing) { AccountEditor(account: account) }
        }
    }
}
