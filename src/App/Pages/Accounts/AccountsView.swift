import Application
import Domain
import Foundation
import SwiftUI

struct AccountsView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme
    @State private var adding = false
    @State private var showingNetWorthHistory = false
    @State private var pendingDelete: Account?
    @State private var accountError: String?

    private var positiveColor: Color {
        scheme == .dark ? .mint : Color(red: 0.06, green: 0.61, blue: 0.44)
    }

    private var negativeColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    var body: some View {
        let summary = AccountSummary(model.ledger)
        let portfolio = model.investmentsPortfolioSummary(calendar: calendar)
        List {
            heroSection(summary: summary)
            if !summary.standardBalances.isEmpty {
                standardAccountsSection(summary: summary)
            }
            if !summary.investmentBalances.isEmpty {
                investmentsSection(summary: summary, portfolio: portfolio)
            }
            if !summary.archivedBalances.isEmpty {
                archivedSection(summary: summary)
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
        .navigationDestination(isPresented: $showingNetWorthHistory) {
            BalanceHistoryView(accountID: nil)
        }
        .toolbar {
            if summary.standardBalances.count > 1 || summary.investmentBalances.count > 1 {
                EditButton()
            }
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

    // MARK: - Sections

    private func heroSection(summary: AccountSummary) -> some View {
        Button {
            TrayHaptics.shared.selection()
            showingNetWorthHistory = true
        } label: {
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
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("accounts.summary")
        .accessibilityHint("View net worth history")
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    private func standardAccountsSection(summary: AccountSummary) -> some View {
        Section("Accounts") {
            ForEach(summary.standardBalances) { item in
                accountRow(item)
            }
            .onMove { source, destination in
                moveStandardAccounts(from: source, to: destination, summary: summary)
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private func investmentsSection(summary: AccountSummary, portfolio: InvestmentsPortfolioSummary) -> some View {
        Section("Investments") {
            portfolioSummaryRow(portfolio)
            ForEach(summary.investmentBalances) { item in
                investmentAccountRow(item, investmentSummary: portfolio.accountSummaries[item.id])
            }
            .onMove { source, destination in
                moveInvestmentAccounts(from: source, to: destination, summary: summary)
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private func archivedSection(summary: AccountSummary) -> some View {
        Section("Archived") {
            ForEach(summary.archivedBalances) { item in
                accountRow(item)
            }
        }
        .listRowBackground(Color.financeCard)
    }

    // MARK: - Rows & Metrics

    private func portfolioSummaryRow(_ portfolio: InvestmentsPortfolioSummary) -> some View {
        let gainColor: Color = portfolio.totalGainBaseCents > 0
            ? positiveColor
            : (portfolio.totalGainBaseCents < 0 ? negativeColor : .secondary)
        let returnColor: Color = (portfolio.totalReturnRate ?? 0) > 0
            ? positiveColor
            : ((portfolio.totalReturnRate ?? 0) < 0 ? negativeColor : .secondary)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Portfolio value")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    privacy.amountText(model.money(portfolio.totalValueBaseCents))
                        .font(.title3.weight(.bold).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Spacer(minLength: 8)
                Text(portfolio.baseCurrencyCode)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.financePaper, in: Capsule())
            }

            Divider()

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                portfolioMetric(
                    title: "Total gain",
                    value: privacy.amountText(InvestmentFormat.signedMoney(portfolio.totalGainBaseCents, currency: portfolio.baseCurrencyCode)),
                    color: gainColor
                )
                portfolioMetric(
                    title: "Return",
                    value: Text(InvestmentFormat.signedPercent(portfolio.totalReturnRate)),
                    color: returnColor
                )
                portfolioMetric(
                    title: "Updated",
                    value: Text(portfolio.lastUpdated.map(InvestmentFormat.shortDate) ?? "Never"),
                    color: .secondary
                )
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("accounts.investments.summary")
    }

    private func portfolioMetric(title: String, value: Text, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            value
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func investmentAccountRow(_ item: AccountBalance, investmentSummary: InvestmentAccountSummary?) -> some View {
        let account = item.account
        let totalGain = investmentSummary?.totalGainCents ?? 0
        let returnRate = investmentSummary?.totalReturnRate
        let lastUpdated = investmentSummary?.latestValuation?.valuation.date
        let gainColor: Color = totalGain > 0 ? positiveColor : (totalGain < 0 ? negativeColor : .secondary)

        let subtitleParts: [String] = [
            account.institution,
            account.last4.map { "···\($0)" },
            lastUpdated.map { "Updated \(InvestmentFormat.shortDate($0))" } ?? "Not updated yet"
        ].compactMap { $0 }

        let gainLabel: String = {
            guard investmentSummary?.latestValuation != nil else { return "No valuations" }
            let signed = privacy.mask(InvestmentFormat.signedMoney(totalGain, currency: item.currencyCode))
            if let returnRate {
                return "\(signed) (\(InvestmentFormat.signedPercent(returnRate)))"
            }
            return signed
        }()

        let gainAccessibility: String = {
            guard investmentSummary?.latestValuation != nil else { return "No valuations" }
            let signed = privacy.accessibilityAmount(InvestmentFormat.signedMoney(totalGain, currency: item.currencyCode))
            if let returnRate {
                return "\(signed), \(InvestmentFormat.signedPercent(returnRate))"
            }
            return signed
        }()

        return NavigationLink {
            AccountHistoryView(accountID: item.id)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: account.kind.icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .frame(width: 40, height: 40)
                    .background(Color.financeAccent.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(account.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(subtitleParts.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 3) {
                    privacy.amountText(MoneyInput.display(item.displayAmount, currency: item.currencyCode))
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(gainLabel)
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(investmentSummary?.latestValuation == nil ? .secondary : gainColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .accessibilityLabel(gainAccessibility)
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .accessibilityIdentifier("accounts.\(account.name)")
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            accountSwipeActions(item)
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
            accountSwipeActions(item)
        }
    }

    @ViewBuilder
    private func accountSwipeActions(_ item: AccountBalance) -> some View {
        let account = item.account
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

    // MARK: - Reordering

    private func moveStandardAccounts(from source: IndexSet, to destination: Int, summary: AccountSummary) {
        var standardIDs = summary.standardBalances.map(\.id)
        standardIDs.move(fromOffsets: source, toOffset: destination)
        let allIDs = standardIDs + summary.investmentBalances.map(\.id)
        reorder(ids: allIDs)
    }

    private func moveInvestmentAccounts(from source: IndexSet, to destination: Int, summary: AccountSummary) {
        var investmentIDs = summary.investmentBalances.map(\.id)
        investmentIDs.move(fromOffsets: source, toOffset: destination)
        let allIDs = summary.standardBalances.map(\.id) + investmentIDs
        reorder(ids: allIDs)
    }

    private func reorder(ids: [UUID]) {
        do {
            try model.reorderAccounts(ids: ids)
        } catch {
            accountError = error.localizedDescription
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
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var editing = false
    @State private var showingBalanceHistory = false
    @State private var undoingMovement: GoalMovement?
    @State private var movementError: String?
    @State private var addingValuation = false
    @State private var editingValuation: InvestmentValuation?
    @State private var pendingDeleteValuation: InvestmentValuation?
    @State private var valuationError: String?

    var body: some View {
        if let account = model.ledger.accounts.first(where: { $0.id == accountID && !$0.isDeleted }) {
            let summary = AccountBalance(account, in: model.ledger)
            let entries = AccountActivity.history(for: accountID, in: model.ledger, search: search)
            let baseEquivalent = summary.owed > 0 ? summary.baseOwed : summary.baseBalance
            let investmentSummary = account.kind == .investment
                ? model.investmentSummary(for: accountID, calendar: calendar)
                : nil

            List {
                heroCard(account: account, summary: summary, baseEquivalent: baseEquivalent, investmentSummary: investmentSummary)

                if let investmentSummary {
                    investmentReturnsSection(summary: investmentSummary)
                }

                activitySection(entries: entries)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle(account.name)
            .navigationDestination(isPresented: $showingBalanceHistory) {
                BalanceHistoryView(accountID: accountID)
            }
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
            .sheet(isPresented: $addingValuation) {
                InvestmentValuationView(account: account)
            }
            .sheet(item: $editingValuation) { valuation in
                InvestmentValuationView(account: account, existing: valuation)
            }
            .alert("Delete valuation?", isPresented: Binding(
                get: { pendingDeleteValuation != nil },
                set: { if !$0 { pendingDeleteValuation = nil } }
            ), presenting: pendingDeleteValuation) { valuation in
                Button("Delete", role: .destructive) {
                    do {
                        try model.deleteInvestmentValuation(id: valuation.id)
                    } catch {
                        valuationError = error.localizedDescription
                    }
                }
                .accessibilityIdentifier("valuation.deleteConfirm")
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Deleting this valuation recalculates returns for subsequent updates.")
            }
            .alert("Couldn’t update valuation", isPresented: Binding(
                get: { valuationError != nil },
                set: { if !$0 { valuationError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(valuationError ?? "")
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

    private func heroCard(
        account: Account,
        summary: AccountBalance,
        baseEquivalent: Int64,
        investmentSummary: InvestmentAccountSummary?
    ) -> some View {
        Button {
            TrayHaptics.shared.selection()
            showingBalanceHistory = true
        } label: {
            AccountHeroCard(
                title: summary.label,
                value: MoneyInput.display(summary.displayAmount, currency: summary.currencyCode),
                isNegative: summary.balance < 0,
                badge: summary.currencyCode,
                systemImage: account.kind.icon
            ) {
                if let investmentSummary {
                    investmentHeroFooter(
                        summary: summary,
                        baseEquivalent: baseEquivalent,
                        investmentSummary: investmentSummary
                    )
                } else {
                    accountHeroFooter(account: account, summary: summary, baseEquivalent: baseEquivalent)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("account.hero")
        .accessibilityHint("View balance history")
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    private func investmentHeroFooter(
        summary: AccountBalance,
        baseEquivalent: Int64,
        investmentSummary: InvestmentAccountSummary
    ) -> some View {
        let latest = investmentSummary.latestValuation
        let latestBadgeText: String = {
            guard let latest else { return "No valuations yet" }
            let signed = privacy.mask(InvestmentFormat.signedMoney(latest.gainCents, currency: summary.currencyCode))
            if let rate = latest.returnRate {
                return "\(signed) (\(InvestmentFormat.signedPercent(rate)))"
            }
            return signed
        }()
        let latestBadgeAccessibility: String = {
            guard let latest else { return "No valuations yet" }
            let signed = privacy.accessibilityAmount(InvestmentFormat.signedMoney(latest.gainCents, currency: summary.currencyCode))
            if let rate = latest.returnRate {
                return "\(signed), \(InvestmentFormat.signedPercent(rate))"
            }
            return signed
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text(latestBadgeText)
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.16), in: Capsule())
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityLabel(latestBadgeAccessibility)
                Spacer(minLength: 4)
                if let latest {
                    Text("Updated \(InvestmentFormat.shortDate(latest.valuation.date))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(1)
                }
            }
            if summary.isForeign {
                HStack {
                    Text(summary.account.kind.title)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.75))
                    Spacer(minLength: 4)
                    privacy.amountText("≈ \(model.money(baseEquivalent))")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                }
            }
        }
    }

    private func investmentReturnsSection(summary: InvestmentAccountSummary) -> some View {
        let history = summary.valuationsNewestFirst
        return Section("Returns") {
            InvestmentReturnsCard(summary: summary) {
                addingValuation = true
            }
            ForEach(Array(history.enumerated()), id: \.element.id) { index, item in
                Button {
                    editingValuation = item.valuation
                } label: {
                    InvestmentValuationRow(item: item, currencyCode: summary.currencyCode)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("investment.valuation.\(index)")
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        pendingDeleteValuation = item.valuation
                    }
                    .accessibilityIdentifier("investment.valuation.delete.\(index)")
                    Button("Edit", systemImage: "pencil") {
                        editingValuation = item.valuation
                    }
                    .tint(Color.financeAccent)
                    .accessibilityIdentifier("investment.valuation.edit.\(index)")
                }
                .contextMenu {
                    Button("Edit", systemImage: "pencil") {
                        editingValuation = item.valuation
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        pendingDeleteValuation = item.valuation
                    }
                }
            }
        }
        .listRowBackground(Color.financeCard)
    }

    private func activitySection(entries: [AccountActivity]) -> some View {
        Section("Activity") {
            if entries.isEmpty {
                if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView(
                        "No activity yet",
                        systemImage: "list.bullet.rectangle",
                        description: Text("Purchases, repayments and pot movements will appear here.")
                    )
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
}
