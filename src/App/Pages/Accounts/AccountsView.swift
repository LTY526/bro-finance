import Application
import Domain
import Foundation
import SwiftUI

struct AccountsView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.broListDensity) private var listDensity
    @Environment(\.broTabBarCollapseState) private var tabBarCollapseState
    @State private var adding = false
    @State private var showingGroupReorder = false
    @State private var showingNetWorthHistory = false
    @State private var pendingDelete: Account?
    @State private var accountError: String?

    private var positiveColor: Color { BroColor.statusPositive }
    private var negativeColor: Color { BroColor.statusNegative }

    var body: some View {
        let summary = AccountSummary(model.ledger)
        let portfolio = model.investmentsPortfolioSummary(calendar: calendar)
        List {
            heroSection(summary: summary)
            ForEach(summary.groupedSections) { group in
                if group.kind == .investment {
                    investmentsSection(group: group, summary: summary, portfolio: portfolio)
                } else {
                    accountGroupSection(group: group, summary: summary)
                }
            }
            if !summary.archivedBalances.isEmpty {
                archivedSection(summary: summary)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, BroLayoutMetrics.tabBarScrollClearance, for: .scrollContent)
        .broTrackTabBarScroll()
        .background(BroColor.paper)
        .broFloatingActionOverlay {
            BroFloatingActionButton(label: "Add account", identifier: "accounts.add") {
                adding = true
            }
        }
        .onAppear {
            tabBarCollapseState?.expand()
        }
        .tint(BroColor.accent)
        .navigationTitle("Accounts")
        .navigationDestination(isPresented: $showingNetWorthHistory) {
            BalanceHistoryView(accountID: nil)
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if summary.groupedSections.count > 1 {
                    Button {
                        showingGroupReorder = true
                    } label: {
                        Label("Reorder groups", systemImage: "arrow.up.arrow.down")
                    }
                    .accessibilityIdentifier("accounts.reorderGroups")
                }
                if summary.groupedSections.contains(where: { $0.items.count > 1 }) {
                    EditButton()
                }
            }
        }
        .sheet(isPresented: $adding) {
            AccountEditor(account: nil, defaultCurrency: model.currencyCode)
        }
        .sheet(isPresented: $showingGroupReorder) {
            AccountGroupOrderSheet(currentOrder: model.ledger.accountGroupOrder)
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
                if summary.totalHeldInstallments > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.caption2)
                            .accessibilityHidden(true)
                        Text("Pending card installments:")
                            .font(.caption2.weight(.medium))
                        privacy.amountText(model.money(summary.totalHeldInstallments))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                    }
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("accounts.summary")
        .accessibilityHint("View net worth history")
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    private func accountGroupSection(group: AccountGroupSection, summary: AccountSummary) -> some View {
        Section {
            ForEach(group.items) { item in
                compactAccountRow(item)
                    .broTableListRow(density: listDensity)
            }
            .onMove { source, destination in
                moveAccounts(in: group.kind, from: source, to: destination, summary: summary)
            }
        } header: {
            groupHeader(group: group)
        }
    }

    private func investmentsSection(group: AccountGroupSection, summary: AccountSummary, portfolio: InvestmentsPortfolioSummary) -> some View {
        Section {
            portfolioSummaryRow(portfolio)
                .listRowBackground(BroColor.card)
            ForEach(group.items) { item in
                investmentAccountRow(item, investmentSummary: portfolio.accountSummaries[item.id])
                    .broTableListRow(density: listDensity)
            }
            .onMove { source, destination in
                moveAccounts(in: .investment, from: source, to: destination, summary: summary)
            }
        } header: {
            groupHeader(group: group)
        }
    }

    private func groupHeader(group: AccountGroupSection) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(group.kind.pluralTitle)
                .font(BroTypography.sectionHeader)
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Spacer()
            privacy.amountText(model.money(group.subtotalBaseCents))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(BroColor.accent)
                .textCase(nil)
        }
        .padding(.horizontal, BroLayoutMetrics.headerHorizontalInset)
        .accessibilityElement(children: .combine)
    }

    private func archivedSection(summary: AccountSummary) -> some View {
        Section {
            ForEach(summary.archivedBalances) { item in
                accountRow(item)
                    .broTableListRow(density: listDensity)
            }
        } header: {
            BroSectionHeader("Archived")
        }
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
                BroStatusPill(portfolio.baseCurrencyCode, tint: BroColor.statusNeutral)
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

        var subtitleParts: [String] = []
        var subtitleAccessibilityParts: [String] = []
        if let inst = account.institution {
            subtitleParts.append(inst)
            subtitleAccessibilityParts.append(inst)
        }
        let updatedText = lastUpdated.map { "Updated \(InvestmentFormat.shortDate($0))" } ?? "Not updated yet"
        subtitleParts.append(updatedText)
        subtitleAccessibilityParts.append(updatedText)
        if !account.includeInTotals {
            subtitleParts.append("Excl.")
            subtitleAccessibilityParts.append("Excluded from totals")
        }
        if account.countTransfersAsExpense {
            subtitleParts.append("Expense")
            subtitleAccessibilityParts.append("Transfers count as expense")
        }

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
            HStack(spacing: listDensity.iconToTextGap) {
                Image(systemName: account.kind.icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(account.includeInTotals ? BroColor.accent : .secondary)
                    .frame(width: listDensity.iconSize, height: listDensity.iconSize)
                    .background((account.includeInTotals ? BroColor.accent : Color.secondary).opacity(0.12), in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(account.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let last4 = account.last4 {
                            Text("···\(last4)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    Text(subtitleParts.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .accessibilityLabel(subtitleAccessibilityParts.joined(separator: ", "))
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

    private func compactAccountRow(_ item: AccountBalance) -> some View {
        let account = item.account
        let ccStatus = account.kind == .creditCard ? model.ledger.creditCardStatus(for: account.id, calendar: calendar) : nil
        let loanSummary = account.kind == .loan ? model.ledger.loanSummary(for: account.id, calendar: calendar) : nil

        var metaParts: [String] = []
        var metaAccessibilityParts: [String] = []
        if let inst = account.institution {
            metaParts.append(inst)
            metaAccessibilityParts.append(inst)
        }
        if item.reserved > 0 {
            let compact = MoneyInput.compactDisplay(item.reserved, currency: item.currencyCode)
            let full = MoneyInput.display(item.reserved, currency: item.currencyCode)
            metaParts.append("Reserved \(privacy.mask(compact))")
            metaAccessibilityParts.append("Reserved \(privacy.accessibilityAmount(full))")
        }
        if let ccStatus {
            if let avail = ccStatus.availableLimitCents {
                let compact = MoneyInput.compactDisplay(avail, currency: item.currencyCode)
                let full = MoneyInput.display(avail, currency: item.currencyCode)
                metaParts.append("Avail \(privacy.mask(compact))")
                metaAccessibilityParts.append("Available \(privacy.accessibilityAmount(full))")
            } else if ccStatus.heldInstallmentsCents > 0 {
                let compact = MoneyInput.compactDisplay(ccStatus.heldInstallmentsCents, currency: item.currencyCode)
                let full = MoneyInput.display(ccStatus.heldInstallmentsCents, currency: item.currencyCode)
                metaParts.append("Held \(privacy.mask(compact))")
                metaAccessibilityParts.append("Held installments \(privacy.accessibilityAmount(full))")
            }
            if let due = ccStatus.nextDueDate {
                let dueStr = "Due \(due.formatted(.dateTime.day().month(.abbreviated)))"
                metaParts.append(dueStr)
                metaAccessibilityParts.append(dueStr)
            }
        }
        if let loanSummary, loanSummary.method != .simple {
            let rateStr = String(format: "%.2f%%", loanSummary.currentAnnualRate)
            metaParts.append(rateStr)
            metaAccessibilityParts.append(rateStr)
            if loanSummary.estimatedRemainingMonths > 0 {
                let rem = loanSummary.estimatedRemainingMonths >= 24
                    ? "\(loanSummary.estimatedRemainingMonths / 12)y left"
                    : "\(loanSummary.estimatedRemainingMonths)m left"
                metaParts.append(rem)
                metaAccessibilityParts.append(rem)
            }
        }
        if !account.includeInTotals {
            metaParts.append("Excl.")
            metaAccessibilityParts.append("Excluded from totals")
        }
        if account.countTransfersAsExpense {
            metaParts.append("Expense")
            metaAccessibilityParts.append("Transfers count as expense")
        }

        let amountText = MoneyInput.display(item.displayAmount, currency: item.currencyCode)

        return NavigationLink {
            AccountHistoryView(accountID: item.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: listDensity.iconToTextGap) {
                    Image(systemName: account.kind.icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(account.includeInTotals ? BroColor.accent : .secondary)
                        .frame(width: listDensity.iconSize, height: listDensity.iconSize)
                        .background((account.includeInTotals ? BroColor.accent : Color.secondary).opacity(0.12), in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 5) {
                            Text(account.name)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if let last4 = account.last4 {
                                Text("···\(last4)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                        if !metaParts.isEmpty {
                            Text(metaParts.joined(separator: " · "))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .truncationMode(.tail)
                                .accessibilityLabel(metaAccessibilityParts.joined(separator: ", "))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .trailing, spacing: 1) {
                        privacy.amountText(amountText)
                            .font(.body.weight(.semibold).monospacedDigit())
                            .foregroundStyle((item.owed > 0 || item.balance < 0) ? negativeColor : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .accessibilityLabel(
                                account.kind.isLiability
                                    ? "\(item.label) \(privacy.accessibilityAmount(amountText))"
                                    : privacy.accessibilityAmount(amountText)
                            )
                        if item.isForeign {
                            privacy.amountText("≈ \(model.money(item.owed > 0 ? item.baseOwed : item.baseBalance))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                if let ccStatus, ccStatus.creditLimit != nil {
                    CreditCardLimitBar(
                        usedFraction: ccStatus.usedFraction,
                        heldFraction: ccStatus.heldFraction,
                        height: 5
                    )
                    .padding(.leading, listDensity.iconSize + listDensity.iconToTextGap)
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

    private func accountRow(_ item: AccountBalance) -> some View {
        compactAccountRow(item)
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
            .tint(BroColor.accent)
            .accessibilityIdentifier("accounts.\(action.lowercased()).\(account.name)")
        }
    }

    // MARK: - Reordering

    private func moveAccounts(in kind: AccountKind, from source: IndexSet, to destination: Int, summary: AccountSummary) {
        var groupIDs = summary.balances.filter { $0.account.kind == kind }.map(\.id)
        groupIDs.move(fromOffsets: source, toOffset: destination)

        var nextQueue = groupIDs
        let allIDs: [UUID] = summary.balances.map { item in
            if item.account.kind == kind {
                return nextQueue.removeFirst()
            }
            return item.id
        }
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
        isNegative ? BroColor.heroNegative : BroColor.heroHighlight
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
                BroColor.heroSurface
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
    @Environment(\.broListDensity) private var listDensity
    @Environment(\.broTabBarCollapseState) private var tabBarCollapseState
    @State private var search = ""
    @State private var editing = false
    @State private var showingBalanceHistory = false
    @State private var undoingMovement: GoalMovement?
    @State private var movementError: String?
    @State private var addingValuation = false
    @State private var editingValuation: InvestmentValuation?
    @State private var pendingDeleteValuation: InvestmentValuation?
    @State private var valuationError: String?
    @State private var syncingLoanBalance = false
    @State private var updatingLoanRate = false
    @State private var addingTransaction = false

    var body: some View {
        if let account = model.ledger.accounts.first(where: { $0.id == accountID && !$0.isDeleted }) {
            let summary = AccountBalance(account, in: model.ledger)
            let entries = AccountActivity.history(for: accountID, in: model.ledger, search: search)
            let baseEquivalent = summary.owed > 0 ? summary.baseOwed : summary.baseBalance
            let investmentSummary = account.kind == .investment
                ? model.investmentSummary(for: accountID, calendar: calendar)
                : nil
            let ccStatus = account.kind == .creditCard
                ? model.ledger.creditCardStatus(for: accountID, calendar: calendar)
                : nil
            let loanSummary = account.kind == .loan
                ? model.ledger.loanSummary(for: accountID, calendar: calendar)
                : nil

            List {
                heroCard(account: account, summary: summary, baseEquivalent: baseEquivalent, investmentSummary: investmentSummary)

                if let ccStatus {
                    Section("Credit limit & cycle") {
                        CreditCardDetailCard(account: account, status: ccStatus) {
                            editing = true
                        }
                    }
                    .listRowBackground(BroColor.card)
                }

                if let loanSummary {
                    Section("Loan & mortgage") {
                        LoanDetailCard(
                            account: account,
                            summary: loanSummary,
                            onUpdateRate: { updatingLoanRate = true },
                            onSyncBalance: { syncingLoanBalance = true },
                            onConfigure: { editing = true }
                        )
                    }
                    .listRowBackground(BroColor.card)
                }

                if account.kind != .loan,
                   account.kind.supportsTransferAsExpense,
                   account.countTransfersAsExpense {
                    Section("Transfer-Expense") {
                        TransferAsExpenseBadge(category: account.effectiveTransferExpenseCategory) {
                            editing = true
                        }
                    }
                    .listRowBackground(BroColor.card)
                }

                if let investmentSummary {
                    investmentReturnsSection(summary: investmentSummary)
                }

                activitySections(entries: entries, currencyCode: summary.currencyCode)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .contentMargins(.bottom, account.isArchived ? 0 : BroLayoutMetrics.tabBarScrollClearance, for: .scrollContent)
            .broTrackTabBarScroll()
            .background(BroColor.paper)
            .navigationTitle(account.name)
            .navigationDestination(isPresented: $showingBalanceHistory) {
                BalanceHistoryView(accountID: accountID)
            }
            .broFloatingActionOverlay(isVisible: !account.isArchived) {
                AccountFloatingAddOverlay {
                    addingTransaction = true
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Search transactions")
            .onAppear {
                tabBarCollapseState?.expand()
            }
            .toolbar {
                Button("Edit") { editing = true }
                    .accessibilityIdentifier("account.edit")
            }
            .sheet(isPresented: $addingTransaction) {
                ExpenseView(purchase: nil, initialAccountID: account.id)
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
            .sheet(isPresented: $syncingLoanBalance) {
                LoanBalanceSyncSheet(account: account, currentRemainingCents: summary.owed)
            }
            .sheet(isPresented: $updatingLoanRate) {
                LoanRateUpdateSheet(account: account)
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
                GoalMovementRow(movement: movement, showDate: false)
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
        } else if entry.isAdjustment {
            let formattedAmount = MoneyInput.display(entry.amount, currency: entry.currencyCode)
            TransactionRow(
                title: Text(entry.title),
                subtitle: Text(entry.subtitle(showDate: false)),
                amount: privacy.amountText(entry.amount > 0 ? "+\(formattedAmount)" : formattedAmount),
                systemImage: "arrow.triangle.2.circlepath"
            )
            .broTone(.neutral)
            .accessibilityIdentifier("account.entry.\(index)")
        } else if let purchaseID = entry.purchaseID {
            let formattedAmount = MoneyInput.display(entry.amount, currency: entry.currencyCode)
            NavigationLink {
                PurchaseDetailView(purchaseID: purchaseID)
            } label: {
                TransactionRow(
                    title: Text(entry.title),
                    subtitle: Text(entry.subtitle(showDate: false)),
                    amount: privacy.amountText(entry.amount > 0 ? "+\(formattedAmount)" : formattedAmount),
                    systemImage: entry.amount > 0 ? "arrow.down.left" : CategoryCatalog.icon(for: entry.category, in: model.ledger, kind: .expense)
                )
                .broTone(entry.amount > 0 ? .positive : .negative)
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
                    .tint(BroColor.accent)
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
        .listRowBackground(BroColor.card)
    }

    @ViewBuilder
    private func activitySections(entries: [AccountActivity], currencyCode: String) -> some View {
        if entries.isEmpty {
            Section("Activity") {
                if search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    ContentUnavailableView(
                        "No activity yet",
                        systemImage: "list.bullet.rectangle",
                        description: Text("Transactions, repayments and pot movements will appear here.")
                    )
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
            .listRowBackground(BroColor.card)
        } else {
            let indexed = Array(entries.enumerated())
            let grouped = DatedSection.group(indexed, date: { $0.element.date }, calendar: calendar)
            ForEach(grouped) { group in
                let net = Int64(clamping: group.items.reduce(Int128(0)) { partial, item in
                    item.element.goalMovement == nil ? partial + Int128(item.element.amount) : partial
                })
                let hasNonGoal = group.items.contains { $0.element.goalMovement == nil }
                let subtotal: (text: String, tone: TransactionDateSectionHeader.Tone)? = {
                    guard hasNonGoal else { return nil }
                    if net > 0 {
                        return ("+\(MoneyInput.display(net, currency: currencyCode))", .positive)
                    }
                    if net < 0 {
                        return (MoneyInput.display(net, currency: currencyCode), .negative)
                    }
                    return (MoneyInput.display(0, currency: currencyCode), .neutral)
                }()
                Section {
                    ForEach(group.items, id: \.element.id) { index, entry in
                        activityRow(entry: entry, index: index)
                            .broTableListRow(density: listDensity)
                    }
                } header: {
                    TransactionDateSectionHeader(
                        day: group.day,
                        subtotalText: subtotal?.text,
                        subtotalTone: subtotal?.tone ?? .neutral
                    )
                }
            }
        }
    }
}

private struct AccountFloatingAddOverlay: View {
    @Environment(\.isSearching) private var isSearching
    @Environment(\.broTabBarCollapseState) private var collapseState
    let action: () -> Void

    var body: some View {
        ZStack {
            if !isSearching {
                BroFloatingActionButton(
                    label: "Add transaction",
                    identifier: "account.addTransaction",
                    action: action
                )
            }
        }
        .onChange(of: isSearching) { _, _ in
            collapseState?.expand()
        }
    }
}
