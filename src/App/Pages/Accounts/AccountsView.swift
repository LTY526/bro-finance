import Application
import Domain
import Foundation
import SwiftUI

struct AccountsView: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false

    var body: some View {
        let summary = AccountSummary(model.ledger)
        List {
            AccountHeroCard(
                title: "Net balance",
                value: summary.net.map(model.money) ?? "Out of range",
                badge: model.currencyCode,
                footerLabel: "Card debt",
                footerValue: summary.debt.map(model.money) ?? "Out of range",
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
                            subtitle: Text(rowSubtitle(for: item)),
                            amount: Text(MoneyInput.display(item.displayAmount, currency: item.currencyCode)),
                            systemImage: item.account.kind.icon
                        )
                    }
                    .accessibilityIdentifier("accounts.\(item.account.name)")
                }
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
        .sheet(isPresented: $adding) {
            AccountEditor(account: nil, defaultCurrency: model.currencyCode)
        }
    }

    private func rowSubtitle(for item: AccountBalance) -> String {
        let base = item.account.kind == .creditCard ? item.label : item.account.kind.title
        guard item.isForeign else { return base }
        let baseAmount = item.owed > 0 ? item.baseOwed : item.baseBalance
        return "\(base) · \(item.currencyCode) · ≈ \(model.money(baseAmount))"
    }
}

private struct AccountHeroCard: View {
    @Environment(StyleDebugStore.self) private var styleDebug
    let title: String
    let value: String
    let badge: String
    let footerLabel: String
    let footerValue: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 8) {
                    Text(title)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.78))
                    Spacer(minLength: 4)
                    Text(badge)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.white.opacity(0.14), in: Capsule())
                }
                Text(value)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .fontWidth(.expanded)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(Color("Lime"))
                    .contentTransition(.numericText())
            }
            Divider().overlay(.white.opacity(0.16))
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(footerLabel)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer(minLength: 4)
                Text(footerValue)
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background {
            ZStack(alignment: .trailing) {
                Color("Evergreen")
                Image(systemName: systemImage)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.042))
                    .frame(width: 176)
                    .rotationEffect(.degrees(-12))
                    .offset(x: 52)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: styleDebug.cardCornerRadius, style: .continuous))
        }
        .accessibilityElement(children: .combine)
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
            let baseEquivalent = summary.owed > 0 ? summary.baseOwed : summary.baseBalance
            List {
                AccountHeroCard(
                    title: summary.label,
                    value: MoneyInput.display(summary.displayAmount, currency: summary.currencyCode),
                    badge: summary.currencyCode,
                    footerLabel: account.kind.title,
                    footerValue: summary.isForeign ? "≈ \(model.money(baseEquivalent))" : summary.currencyCode,
                    systemImage: account.kind.icon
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
                        let formattedAmount = MoneyInput.display(entry.amount, currency: entry.currencyCode)
                        NavigationLink {
                            PurchaseDetailView(purchaseID: entry.purchaseID)
                        } label: {
                            TransactionRow(
                                title: Text(entry.title),
                                subtitle: Text(entry.subtitle),
                                amount: Text(entry.amount > 0 ? "+\(formattedAmount)" : formattedAmount),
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
