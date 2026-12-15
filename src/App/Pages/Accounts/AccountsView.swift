import Application
import Domain
import Foundation
import SwiftUI

struct AccountsView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @State private var adding = false
    @State private var pendingDelete: Account?
    @State private var accountError: String?

    var body: some View {
        let summary = AccountSummary(model.ledger)
        List {
            AccountHeroCard(
                title: "Net worth",
                value: summary.net.map(model.money) ?? "Out of range",
                isNegative: (summary.net ?? 0) < 0,
                badge: model.currencyCode,
                systemImage: "wallet.bifold.fill"
            ) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    metric("Available", summary.available)
                    if (summary.reserved ?? 0) > 0 {
                        metric("Reserved", summary.reserved)
                    }
                    metric("Debt", summary.debt)
                }
            }
            .accessibilityIdentifier("accounts.summary")
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            Section("Accounts") {
                ForEach(summary.balances) { item in
                    accountRow(item)
                }
                .onMove { source, destination in
                    var ids = summary.balances.map(\.id)
                    ids.move(fromOffsets: source, toOffset: destination)
                    do {
                        try model.reorderAccounts(ids: ids)
                    } catch {
                        accountError = error.localizedDescription
                    }
                }
            }
            .listRowBackground(Color.financeCard)

            if !summary.archivedBalances.isEmpty {
                Section("Archived") {
                    ForEach(summary.archivedBalances) { item in
                        accountRow(item)
                    }
                }
                .listRowBackground(Color.financeCard)
            }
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
        .toolbar {
            if summary.balances.count > 1 { EditButton() }
        }
        .sheet(isPresented: $adding) {
            AccountEditor(account: nil, defaultCurrency: model.currencyCode)
        }
        .alert("Delete account?", isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        ), presenting: pendingDelete) { account in
            Button("Delete", role: .destructive) {
                do {
                    try model.deleteAccount(id: account.id)
                } catch {
                    accountError = error.localizedDescription
                }
            }
            .accessibilityIdentifier("accounts.deleteConfirm")
            Button("Cancel", role: .cancel) {}
        } message: { account in
            Text("This removes \(account.name) from your accounts list. Past transactions using this account will remain in your history.")
        }
        .alert("Couldn’t update accounts", isPresented: Binding(
            get: { accountError != nil },
            set: { if !$0 { accountError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(accountError ?? "")
        }
    }

    private func metric(_ title: String, _ amount: Int64?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.75))
            privacy.amountText(amount.map(model.money) ?? "Out of range")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func accountRow(_ item: AccountBalance) -> some View {
        let account = item.account
        let type = account.kind.isLiability ? item.label : account.kind.title
        let details = [type, account.institution].compactMap { $0 }.joined(separator: " · ")
        let ending = account.last4.map { " ···\($0)" } ?? ""
        let reservedSuffix = item.reserved > 0
            ? " · Reserved \(privacy.mask(MoneyInput.display(item.reserved, currency: item.currencyCode)))"
            : ""
        let accessibleReservedSuffix = item.reserved > 0
            ? " · Reserved \(privacy.accessibilityAmount(MoneyInput.display(item.reserved, currency: item.currencyCode)))"
            : ""
        return NavigationLink {
            AccountHistoryView(accountID: item.id)
        } label: {
            TransactionRow(
                title: Text(account.name),
                subtitle: Text(details + ending + reservedSuffix)
                    .accessibilityLabel(Text(details + ending + accessibleReservedSuffix)),
                amount: privacy.amountText(MoneyInput.display(item.displayAmount, currency: item.currencyCode)),
                systemImage: account.kind.icon
            )
        }
        .accessibilityIdentifier("accounts.\(account.name)")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if model.ledger.canDeleteAccount(id: item.id) {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    pendingDelete = account
                }
                .accessibilityIdentifier("accounts.delete.\(account.name)")
            }
            if account.isArchived || model.ledger.canArchiveAccount(id: item.id) {
                let action = account.isArchived ? "Unarchive" : "Archive"
                Button(action, systemImage: account.isArchived ? "tray.and.arrow.up" : "archivebox") {
                    do {
                        try model.setAccountArchived(!account.isArchived, id: item.id)
                    } catch {
                        accountError = error.localizedDescription
                    }
                }
                .tint(Color.financeAccent)
                .accessibilityIdentifier("accounts.\(action.lowercased()).\(account.name)")
            }
        }
    }
}

struct AccountHeroCard<Footer: View>: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(StyleDebugStore.self) private var styleDebug
    let title: String
    let value: String
    let isNegative: Bool
    let badge: String
    let systemImage: String
    @ViewBuilder let footer: () -> Footer

    private var valueColor: Color {
        isNegative ? Color(red: 1.0, green: 0.45, blue: 0.42) : Color.financeHeroHighlight
    }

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
                privacy.amountText(value)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .fontWidth(.expanded)
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(valueColor)
                    .contentTransition(.numericText())
            }
            Divider().overlay(.white.opacity(0.16))
            footer()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background {
            ZStack(alignment: .trailing) {
                Color.financeHeroSurface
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
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var editing = false
    @State private var undoingMovement: GoalMovement?
    @State private var movementError: String?

    var body: some View {
        if let account = model.ledger.accounts.first(where: { $0.id == accountID && !$0.isDeleted }) {
            let summary = AccountBalance(account, in: model.ledger)
            let entries = AccountActivity.history(for: accountID, in: model.ledger, search: search)
            let baseEquivalent = summary.owed > 0 ? summary.baseOwed : summary.baseBalance
            List {
                AccountHeroCard(
                    title: summary.label,
                    value: MoneyInput.display(summary.displayAmount, currency: summary.currencyCode),
                    isNegative: summary.balance < 0,
                    badge: summary.currencyCode,
                    systemImage: account.kind.icon
                ) {
                    accountHeroFooter(account: account, summary: summary, baseEquivalent: baseEquivalent)
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                Section("Activity") {
                    if entries.isEmpty {
                        if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            ContentUnavailableView("No activity yet", systemImage: "list.bullet.rectangle",
                                description: Text("Purchases, repayments and pot movements will appear here."))
                        } else {
                            ContentUnavailableView.search(text: search)
                        }
                    }
                    ForEach(entries.enumerated(), id: \.element.id) { index, entry in
                        activityRow(entry: entry, index: index)
                    }
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle(account.name)
            .searchable(text: $search, prompt: "Purchase, friend, goal or category")
            .toolbar {
                Button("Edit") { editing = true }
                    .accessibilityIdentifier("account.edit")
            }
            .sheet(isPresented: $editing) {
                AccountEditor(account: account) {
                    dismiss()
                }
            }
            .alert(
                "Undo this movement?",
                isPresented: Binding(
                    get: { undoingMovement != nil },
                    set: { if !$0 { undoingMovement = nil } }
                ),
                presenting: undoingMovement
            ) { movement in
                Button("Undo", role: .destructive) {
                    do {
                        try model.deleteGoalMovement(goalID: movement.goalID, eventID: movement.id)
                    } catch {
                        movementError = error.localizedDescription
                    }
                }
                .accessibilityIdentifier("account.undoGoalMovementConfirm")
                Button("Cancel", role: .cancel) {}
            } message: { movement in
                Text(movement.kind == .goalReserve
                    ? "This reverses the top-up from \(movement.accountName) and unlocks the reserved amount."
                    : "This reverses the withdrawal and reserves the amount back into \(movement.goalName).")
            }
            .alert(
                "Couldn’t undo movement",
                isPresented: Binding(
                    get: { movementError != nil },
                    set: { if !$0 { movementError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(movementError ?? "")
            }
        }
    }

    @ViewBuilder
    private func accountHeroFooter(account: Account, summary: AccountBalance, baseEquivalent: Int64) -> some View {
        if summary.reserved > 0 {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                heroMetric("Available", MoneyInput.display(summary.available, currency: summary.currencyCode))
                heroMetric("Reserved", MoneyInput.display(summary.reserved, currency: summary.currencyCode))
                if summary.isForeign {
                    heroMetric("Base", "≈ \(model.money(baseEquivalent))")
                }
            }
        } else {
            HStack {
                Text(account.kind.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.75))
                Spacer(minLength: 4)
                if summary.isForeign {
                    privacy.amountText("≈ \(model.money(baseEquivalent))")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                }
            }
        }
    }

    private func heroMetric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.75))
            privacy.amountText(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func activityRow(entry: AccountActivity, index: Int) -> some View {
        if let movement = entry.goalMovement {
            NavigationLink {
                SavingsGoalDetailView(goalID: movement.goalID)
            } label: {
                GoalMovementRow(movement: movement)
                    .padding(.vertical, 2)
            }
            .accessibilityIdentifier("account.entry.\(index)")
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if movement.isGoalActive {
                    Button("Undo", systemImage: "arrow.uturn.backward", role: .destructive) {
                        undoingMovement = movement
                    }
                    .accessibilityIdentifier("account.undoGoalMovement.\(index)")
                }
            }
            .contextMenu {
                if movement.isGoalActive {
                    Button("Undo movement", systemImage: "arrow.uturn.backward", role: .destructive) {
                        undoingMovement = movement
                    }
                }
            }
        } else {
            let formattedAmount = MoneyInput.display(entry.amount, currency: entry.currencyCode)
            NavigationLink {
                PurchaseDetailView(purchaseID: entry.purchaseID)
            } label: {
                TransactionRow(
                    title: Text(entry.title),
                    subtitle: Text(entry.subtitle),
                    amount: privacy.amountText(entry.amount > 0 ? "+\(formattedAmount)" : formattedAmount),
                    systemImage: entry.amount > 0 ? "arrow.down.left" : CategoryCatalog.icon(for: entry.category, in: model.ledger, kind: .expense)
                )
                .registryTone(entry.amount > 0 ? .positive : .negative)
            }
            .accessibilityIdentifier("account.entry.\(index)")
        }
    }
}
