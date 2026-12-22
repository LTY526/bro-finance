import Domain
import Foundation
import SwiftUI

struct PurchaseDetailView: View {
    let purchaseID: UUID

    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.registryTheme) private var theme
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var heroAmountSize: CGFloat = 40
    @State private var editing = false
    @State private var selectedShare: Share?
    @State private var confirmingDelete = false
    @State private var pendingUndo: Repayment?
    @State private var previewingReceipt: ReceiptAttachment?
    @State private var auditEntries: [AuditEntry] = []
    @State private var errorMessage: String?

    var body: some View {
        if let purchase = model.ledger.purchases.first(where: { $0.id == purchaseID }) {
            let currency = model.accountCurrency(purchase.accountID)
            ScrollView {
                VStack(spacing: EditorialLayoutMetrics.sectionSpacing) {
                    editorialHeaderHero(purchase: purchase, currency: currency)

                    if purchase.kind != .transfer && purchase.isUncategorized {
                        uncategorizedCallout
                    }

                    if purchase.kind == .expense && !purchase.shares.isEmpty {
                        unifiedSplitSection(purchase: purchase, currency: currency)
                    }

                    if !purchase.receipts.isEmpty {
                        PurchaseDetailReceiptsSection(receipts: purchase.receipts) { attachment in
                            previewingReceipt = attachment
                        }
                    }

                    metadataCard(purchase: purchase)

                    historySection(purchase: purchase)

                    deleteTransactionCard(purchase: purchase)
                }
                .padding(.horizontal, EditorialLayoutMetrics.screenHorizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .contentMargins(.bottom, EditorialLayoutMetrics.tabBarScrollClearance, for: .scrollContent)
            .scrollIndicators(.hidden)
            .background(Color.financePaper)
            .navigationTitle(formattedDate(purchase.date))
            .navigationBarTitleDisplayMode(.inline)
            .task(id: purchase) {
                let store = model.auditLog
                let id = purchase.id
                let loaded = await Task.detached(priority: .userInitiated) {
                    store?.readEntries(limit: 20, entityID: id) ?? []
                }.value
                if !Task.isCancelled {
                    auditEntries = loaded
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Edit") { editing = true }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("detail.edit")
                }
            }
            .sheet(isPresented: $editing) {
                ExpenseView(purchase: purchase)
            }
            .sheet(item: $selectedShare) { share in
                RepaymentSheet(purchaseID: purchaseID, shareID: share.id)
            }
            .sheet(item: $previewingReceipt) { attachment in
                ReceiptPreviewSheet(
                    attachment: attachment,
                    onUnlinkMissing: {
                        unlinkMissingReceipt(id: attachment.id, from: purchase)
                    }
                )
            }
            .alert("Delete this transaction?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    do {
                        let receiptsToDelete = purchase.receipts
                        try model.deletePurchase(id: purchaseID)
                        ReceiptFileStore.shared.delete(receiptsToDelete)
                        dismiss()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .accessibilityIdentifier("detail.deleteConfirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(privacy.hideBalances ? "This removes the transaction and any unpaid shares." : deleteMessage(for: purchase))
            }
            .alert("Undo repayment?", isPresented: Binding(
                get: { pendingUndo != nil },
                set: { if !$0 { pendingUndo = nil } }
            ), presenting: pendingUndo) { payment in
                Button("Undo", role: .destructive) {
                    do {
                        try model.undo(repaymentID: payment.id, for: purchaseID)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
                .accessibilityIdentifier("detail.undoConfirm")
                Button("Cancel", role: .cancel) {}
            } message: { payment in
                let name = purchase.shares.first { $0.id == payment.shareID }?.name ?? "Friend"
                if privacy.hideBalances {
                    Text("This removes the credit to \(model.accountName(payment.accountID)). \(name) will owe that amount again.")
                } else if let credited = payment.creditedAmount {
                    let receivingCurrency = model.accountCurrency(payment.accountID)
                    Text("This removes the \(model.money(credited, currency: receivingCurrency)) credit to \(model.accountName(payment.accountID)) on \(payment.date, style: .date). \(name) will owe \(model.money(payment.amount, currency: currency)) again.")
                } else {
                    Text("This removes the \(model.money(payment.amount, currency: currency)) credit to \(model.accountName(payment.accountID)) on \(payment.date, style: .date). \(name) will owe that amount again.")
                }
            }
            .alert("Couldn’t update transaction", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        } else {
            ContentUnavailableView("Transaction unavailable", systemImage: "receipt")
                .background(Color.financePaper)
        }
    }

    // MARK: - Direction C Editorial Header Hero

    private func editorialHeaderHero(purchase: Purchase, currency: String) -> some View {
        let iconName = purchase.kind == .transfer
            ? "arrow.left.arrow.right"
            : CategoryCatalog.icon(for: purchase.category, in: model.ledger, kind: purchase.kind)

        return VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.financeAccent.opacity(0.16))
                    .frame(width: 54, height: 54)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.financeAccent.opacity(0.28), lineWidth: 1)
                    )
                Image(systemName: iconName)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
            }
            .accessibilityHidden(true)

            Text(purchase.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.center)

            heroAmountView(purchase: purchase, currency: currency)

            if hasFXDetails(for: purchase, currency: currency) {
                detailFXPill(purchase: purchase, currency: currency)
            }

            if !purchase.tags.isEmpty {
                let tagChips = HStack(spacing: 6) {
                    ForEach(Array(purchase.tags.enumerated()), id: \.offset) { _, tag in
                        Text("#\(tag)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.financeAccent)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.financeAccent.opacity(0.14), in: Capsule())
                    }
                }
                ViewThatFits(in: .horizontal) {
                    tagChips
                    ScrollView(.horizontal, showsIndicators: false) {
                        tagChips
                            .padding(.horizontal, 4)
                    }
                }
                .accessibilityIdentifier("detail.tags")
            }

            if purchase.kind == .expense && !purchase.shares.isEmpty {
                HStack(spacing: 10) {
                    EditorialSummaryTile(
                        title: "Your share",
                        value: privacy.amountText(MoneyInput.symbolDisplay(purchase.personalShare, currency: currency)),
                        accented: false
                    )
                    EditorialSummaryTile(
                        title: "Owed to you",
                        value: privacy.amountText(MoneyInput.symbolDisplay(purchase.outstanding, currency: currency)),
                        accented: true
                    )
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    private func heroAmountView(purchase: Purchase, currency: String) -> some View {
        let editDigits = MoneyInput.edit(purchase.total)
        let prefix: String = {
            switch purchase.kind {
            case .expense: "-"
            case .income: "+"
            case .transfer: ""
            }
        }()
        let accessibleAmount = privacy.accessibilityAmount(model.money(purchase.total, currency: currency))
        let kindWord: String = {
            switch purchase.kind {
            case .expense: "Expense"
            case .income: "Income"
            case .transfer: "Transfer"
            }
        }()
        return HStack(alignment: .center, spacing: 8) {
            Text(currency)
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.financeAccent)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.financeAccent.opacity(0.14), in: Capsule())

            privacy.amountText("\(prefix)\(editDigits)")
                .font(.system(size: min(heroAmountSize, 52), weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(purchase.kind == .income ? Color.financeAccent : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(kindWord), \(accessibleAmount)")
    }

    @ViewBuilder
    private func detailFXPill(purchase: Purchase, currency: String) -> some View {
        if purchase.kind == .transfer,
           let destination = purchase.destinationAccountID,
           let received = purchase.destinationTotal,
           model.accountCurrency(destination) != currency {
            let destCurrency = model.accountCurrency(destination)
            let rawReceived = model.money(received, currency: destCurrency)
            let rateSuffix = purchase.exchangeRate.map { " · 1 \(currency) = \(RateFormat.edit($0)) \(destCurrency)" } ?? ""
            Text("Received \(privacy.mask(rawReceived))\(rateSuffix)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.financeAccent)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Color.financeCard, in: Capsule())
                .overlay(Capsule().stroke(Color.financeAccent.opacity(0.28), lineWidth: 1))
                .accessibilityLabel("Received \(privacy.accessibilityAmount(rawReceived))\(rateSuffix)")
        } else if let original = purchase.originalTotal, let code = purchase.originalCurrency {
            let rawOriginal = model.money(original, currency: code)
            let rateSuffix = purchase.exchangeRate.map { " · 1 \(code) = \(RateFormat.edit($0)) \(currency)" } ?? ""
            Text("Originally \(privacy.mask(rawOriginal))\(rateSuffix)")
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.financeAccent)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Color.financeCard, in: Capsule())
                .overlay(Capsule().stroke(Color.financeAccent.opacity(0.28), lineWidth: 1))
                .accessibilityLabel("Originally \(privacy.accessibilityAmount(rawOriginal))\(rateSuffix)")
        } else if currency != model.currencyCode {
            let historicalBase = model.ledger.convert(
                purchase.total, from: currency, to: model.currencyCode, on: purchase.date,
                purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                calendar: calendar
            )
            let liveBase = model.ledger.convert(purchase.total, from: currency, to: model.currencyCode)
            let rawHist = model.money(historicalBase)
            let rawLive = model.money(liveBase)
            let text: String = {
                if model.ledger.historicalFXMode == .transactionDate, historicalBase != liveBase {
                    return "≈ \(privacy.mask(rawHist)) on date · Today \(privacy.mask(rawLive))"
                }
                return "≈ \(privacy.mask(rawHist))"
            }()
            let a11y: String = {
                if model.ledger.historicalFXMode == .transactionDate, historicalBase != liveBase {
                    return "Approximately \(privacy.accessibilityAmount(rawHist)) on date, today \(privacy.accessibilityAmount(rawLive))"
                }
                return "Approximately \(privacy.accessibilityAmount(rawHist))"
            }()
            Text(text)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Color.financeAccent)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(Color.financeCard, in: Capsule())
                .overlay(Capsule().stroke(Color.financeAccent.opacity(0.28), lineWidth: 1))
                .accessibilityLabel(a11y)
                .accessibilityIdentifier("detail.fxReference")
        }
    }

    @ViewBuilder
    private func historySection(purchase: Purchase) -> some View {
        if !auditEntries.isEmpty || purchase.createdAt != nil || purchase.updatedAt != nil {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    if let created = purchase.createdAt {
                        Text("Recorded \(created.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let updated = purchase.updatedAt, updated != purchase.createdAt {
                        Text("Last edited \(updated.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(auditEntries) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(entry.action.displayName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.financeAccent)
                                Spacer(minLength: 8)
                                Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(entry.displayedSummary(hideBalances: privacy.hideBalances))
                                .font(.caption)
                                .foregroundStyle(.primary)
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Change History")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    if !auditEntries.isEmpty {
                        Text("\(auditEntries.count)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .registrySurface()
            .accessibilityIdentifier("detail.history")
        }
    }

    private func metadataCard(purchase: Purchase) -> some View {
        let dividerLeading: CGFloat = 52
        let categoryDisplay = purchase.category.replacingOccurrences(of: "/", with: " · ")
        let transferEffect = model.ledger.transferAccountingEffect(for: purchase)
        let dateText = formattedDate(purchase.date)
        let timeText = purchase.date.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
        )
        let accountIcon = model.ledger.accounts.first(where: { $0.id == purchase.accountID })?.kind.icon ?? "creditcard"
        let destIcon = purchase.destinationAccountID
            .flatMap { id in model.ledger.accounts.first(where: { $0.id == id })?.kind.icon }
            ?? "arrow.down.left.circle"

        return VStack(spacing: 0) {
            if purchase.kind == .transfer {
                metadataRow(
                    label: "From",
                    value: model.accountName(purchase.accountID),
                    icon: accountIcon
                )
                Divider().padding(.leading, dividerLeading)
                metadataRow(
                    label: "To",
                    value: purchase.destinationAccountID.map(model.accountName) ?? "Unknown",
                    icon: destIcon
                )
                if case .expense(let expCategory, _) = transferEffect {
                    Divider().padding(.leading, dividerLeading)
                    metadataRow(
                        label: "Counted as",
                        value: "Expense · \(expCategory.replacingOccurrences(of: "/", with: " · "))",
                        icon: CategoryCatalog.icon(for: expCategory, in: model.ledger, kind: .expense),
                        accessibilityValue: "Expense · \(expCategory)"
                    )
                } else if case .income = transferEffect {
                    Divider().padding(.leading, dividerLeading)
                    metadataRow(
                        label: "Counted as",
                        value: "Income",
                        icon: "arrow.down.left"
                    )
                }
            } else {
                metadataRow(
                    label: purchase.kind == .income ? "Deposit to" : "Account",
                    value: model.accountName(purchase.accountID),
                    icon: accountIcon
                )
                Divider().padding(.leading, dividerLeading)
                metadataRow(
                    label: "Category",
                    value: categoryDisplay,
                    icon: CategoryCatalog.icon(for: purchase.category, in: model.ledger, kind: purchase.kind),
                    accessibilityValue: purchase.category
                )
            }

            Divider().padding(.leading, dividerLeading)
            metadataRow(
                label: "Date",
                value: "\(dateText) · \(timeText)",
                icon: "calendar"
            )
        }
        .padding(.vertical, 4)
        .registrySurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("detail.metadataCard")
    }

    private func metadataRow(
        label: String,
        value: String,
        icon: String,
        accessibilityValue: String? = nil
    ) -> some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        metadataIcon(icon)
                        Text(label)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.leading, 38)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(spacing: 10) {
                    metadataIcon(icon)
                    Text(label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(value)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.trailing)
                        .lineLimit(2)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(accessibilityValue ?? value)")
    }

    private func metadataIcon(_ icon: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.financePaper)
                .frame(width: 28, height: 28)
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityHidden(true)
    }

    private var uncategorizedCallout: some View {
        Button {
            editing = true
        } label: {
            HStack(spacing: 8) {
                Label("Uncategorized", systemImage: "questionmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.14), in: Capsule())
                Spacer()
                Text("Choose category")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
            }
            .padding(.horizontal, EditorialLayoutMetrics.outerCardPadding + EditorialLayoutMetrics.headerHorizontalInset)
            .padding(.vertical, 12)
            .registrySurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("detail.recategorize")
    }

    private func hasFXDetails(for purchase: Purchase, currency: String) -> Bool {
        if purchase.originalTotal != nil && purchase.originalCurrency != nil { return true }
        if currency != model.currencyCode { return true }
        if purchase.kind == .transfer,
           let destination = purchase.destinationAccountID,
           purchase.destinationTotal != nil,
           model.accountCurrency(destination) != currency {
            return true
        }
        return false
    }

    // MARK: - Direction B Unified Split & Repayments Inset Sub-Cards

    private func unifiedSplitSection(purchase: Purchase, currency: String) -> some View {
        let settledCount = purchase.shares.filter { purchase.remaining(for: $0.id) == 0 }.count
        let totalFriends = purchase.shares.count
        let repaymentsFooter: String? = purchase.repayments.isEmpty
            ? nil
            : "Undo a friend’s repayments before removing them from the split, or undo all repayments before deleting this expense."

        return EditorialCardContainer(
            title: "SPLIT & REPAYMENTS",
            trailing: "\(settledCount) of \(totalFriends) settled",
            footer: repaymentsFooter
        ) {
            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                youInsetSubCard(purchase: purchase, currency: currency)

                ForEach(Array(purchase.shares.enumerated()), id: \.element.id) { index, share in
                    friendInsetSubCard(
                        purchase: purchase,
                        currency: currency,
                        share: share,
                        index: index
                    )
                }
            }
        }
    }

    private func youInsetSubCard(purchase: Purchase, currency: String) -> some View {
        HStack(spacing: 8) {
            Text("You")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
            Text("Your share")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.08), in: Capsule())
            Spacer(minLength: 8)
            privacy.amountText(MoneyInput.symbolDisplay(purchase.personalShare, currency: currency))
                .font(.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
        .padding(.vertical, 12)
        .editorialInsetSubCard()
    }

    private func friendInsetSubCard(
        purchase: Purchase,
        currency: String,
        share: Share,
        index: Int
    ) -> some View {
        let repaid = purchase.repaid(for: share.id)
        let remaining = purchase.remaining(for: share.id)
        let overpaid = purchase.overpaid(for: share.id)
        let isPaid = remaining == 0
        let canReopen = share.isSettled && repaid < share.amount
        let friendRepayments = purchase.repayments.enumerated().filter { $0.element.shareID == share.id }

        return VStack(spacing: 0) {
            let left = VStack(alignment: .leading, spacing: 4) {
                Text(share.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                HStack(spacing: 6) {
                    friendStatusPill(
                        currency: currency,
                        share: share,
                        repaid: repaid,
                        remaining: remaining,
                        overpaid: overpaid
                    )
                    if remaining > 0 && remaining < share.amount {
                        let remainingDisplay = MoneyInput.symbolDisplay(remaining, currency: currency)
                        Text("\(privacy.mask(remainingDisplay)) remaining")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                            .accessibilityLabel("\(privacy.accessibilityAmount(remainingDisplay)) remaining")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            let right = HStack(spacing: 8) {
                privacy.amountText(MoneyInput.symbolDisplay(share.amount, currency: currency))
                    .font(.body.weight(.semibold).monospacedDigit())
                    .foregroundStyle(isPaid ? Color.secondary : Color.primary)
                    .fixedSize()
                if remaining > 0 {
                    Button {
                        TrayHaptics.shared.selection()
                        selectedShare = share
                    } label: {
                        Text("+ Repay")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.financeAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .contentShape(Capsule())
                    .fixedSize()
                    .accessibilityIdentifier("detail.repay.\(index)")
                    .accessibilityHint("Record a payment from \(share.name)")

                    Menu {
                        Button {
                            setShareSettled(true, share: share)
                        } label: {
                            Label("Mark settled", systemImage: "checkmark.circle")
                        }
                        .accessibilityIdentifier("detail.settle.\(index)")
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Circle())
                    }
                    .fixedSize()
                    .accessibilityLabel("More actions for \(share.name)")
                    .accessibilityIdentifier("detail.friendActions.\(index)")
                } else if canReopen {
                    Button {
                        TrayHaptics.shared.selection()
                        setShareSettled(false, share: share)
                    } label: {
                        Text("Reopen")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .contentShape(Capsule())
                    .fixedSize()
                    .accessibilityIdentifier("detail.reopen.\(index)")
                    .accessibilityHint("Reopen unpaid balance for \(share.name)")
                }
            }

            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        left
                        right
                    }
                } else {
                    HStack(alignment: .center, spacing: 8) {
                        left
                        right
                    }
                }
            }
            .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
            .padding(.vertical, 12)

            if !friendRepayments.isEmpty {
                Divider()
                    .overlay(Color.primary.opacity(0.06))

                VStack(spacing: 0) {
                    ForEach(Array(friendRepayments.enumerated()), id: \.element.element.id) { localOffset, entry in
                        let globalIndex = entry.offset
                        let payment = entry.element
                        repaymentAuditFooterRow(
                            currency: currency,
                            payment: payment,
                            globalIndex: globalIndex
                        )
                        if localOffset < friendRepayments.count - 1 {
                            Divider()
                                .overlay(Color.primary.opacity(0.05))
                                .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
                        }
                    }
                }
                .background(Color.financeAccent.opacity(0.06))
            }
        }
        .editorialInsetSubCard()
        .contextMenu {
            if remaining > 0 {
                Button {
                    setShareSettled(true, share: share)
                } label: {
                    Label("Mark settled", systemImage: "checkmark.circle")
                }
                .accessibilityIdentifier("detail.settle.\(index)")
            } else if canReopen {
                Button {
                    setShareSettled(false, share: share)
                } label: {
                    Label("Reopen share", systemImage: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("detail.reopen.\(index)")
            }
        }
    }

    private func repaymentAuditFooterRow(
        currency: String,
        payment: Repayment,
        globalIndex: Int
    ) -> some View {
        let account = model.accountName(payment.accountID)
        let receivingCurrency = model.accountCurrency(payment.accountID)
        let displayAmount = payment.creditedAmount ?? payment.amount
        let displayCurrency = payment.creditedAmount != nil ? receivingCurrency : currency
        let dateText = formattedDate(payment.date)
        let rawAmount = "+\(MoneyInput.symbolDisplay(displayAmount, currency: displayCurrency))"
        let amountString = privacy.mask(rawAmount)
        let rawOriginal = payment.creditedAmount != nil
            ? MoneyInput.symbolDisplay(payment.amount, currency: currency)
            : nil
        let fxNote = rawOriginal.map { " (\(privacy.mask($0)))" } ?? ""
        let accessibleFXNote = rawOriginal.map { " (\(privacy.accessibilityAmount($0)))" } ?? ""
        let accessibleAudit = "\(privacy.accessibilityAmount(rawAmount))\(accessibleFXNote), \(account), \(dateText)"

        let prefix = Text("↳ ").foregroundStyle(.secondary)
        let amountLabel = Text(amountString).foregroundStyle(Color.financeAccent).fontWeight(.semibold)
        let suffix = Text("\(fxNote) · \(account) · \(dateText)").foregroundStyle(.secondary)

        let auditText = Text("\(prefix)\(amountLabel)\(suffix)")
            .font(.caption.monospacedDigit())
            .lineLimit(typeSize.isAccessibilitySize ? nil : (fxNote.isEmpty ? 1 : 2))
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(accessibleAudit)

        let undoButton = Button(role: .destructive) {
            TrayHaptics.shared.selection()
            pendingUndo = payment
        } label: {
            Text("Undo")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.red.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .contentShape(Capsule())
        .fixedSize()
        .accessibilityIdentifier("detail.undo.\(globalIndex)")
        .accessibilityLabel("Undo repayment")

        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    auditText
                    undoButton
                }
            } else {
                HStack(alignment: .center, spacing: 8) {
                    auditText
                    undoButton
                }
            }
        }
        .padding(.horizontal, EditorialLayoutMetrics.insetRowHorizontalPadding)
        .padding(.vertical, 9)
    }

    private func formattedDate(_ date: Date) -> String {
        EditorialDateFormat.dayMonthYear(
            date,
            calendar: calendar,
            locale: locale,
            timeZone: timeZone
        )
    }

    @ViewBuilder
    private func friendStatusPill(
        currency: String,
        share: Share,
        repaid: Int64,
        remaining: Int64,
        overpaid: Int64
    ) -> some View {
        if overpaid > 0 {
            let overpaidDisplay = MoneyInput.symbolDisplay(overpaid, currency: currency)
            HStack(spacing: 3) {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text("Paid \(privacy.mask("+" + overpaidDisplay))")
                    .font(.caption2.weight(.semibold))
                    .accessibilityLabel("Paid in full, \(privacy.accessibilityAmount(overpaidDisplay)) extra")
            }
            .foregroundStyle(Color.financeAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.financeAccent.opacity(0.14), in: Capsule())
            .fixedSize()
        } else if remaining == 0 && share.isSettled && repaid < share.amount {
            HStack(spacing: 3) {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text("Settled")
                    .font(.caption2.weight(.semibold))
                    .accessibilityLabel("Settled")
            }
            .foregroundStyle(Color.teal)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.teal.opacity(0.14), in: Capsule())
            .fixedSize()
        } else if remaining == 0 {
            HStack(spacing: 3) {
                Image(systemName: "checkmark")
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
                Text("Paid")
                    .font(.caption2.weight(.semibold))
                    .accessibilityLabel("Paid in full")
            }
            .foregroundStyle(Color.financeAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.financeAccent.opacity(0.14), in: Capsule())
            .fixedSize()
        } else {
            Text("Pending")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.15), in: Capsule())
                .fixedSize()
                .accessibilityLabel("Pending")
        }
    }

    // MARK: - Delete Card

    private func deleteTransactionCard(purchase: Purchase) -> some View {
        let isBlocked = !purchase.repayments.isEmpty
        return Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            HStack {
                Text("Delete transaction")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isBlocked ? Color.red.opacity(0.45) : Color.red)
                Spacer()
                if isBlocked {
                    Text("Undo repayments first")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .registrySurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBlocked)
        .accessibilityIdentifier("detail.delete")
    }

    // MARK: - Helpers

    private func setShareSettled(_ settled: Bool, share: Share) {
        do {
            try model.setSettled(settled, shareID: share.id, for: purchaseID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unlinkMissingReceipt(id attachmentID: UUID, from purchase: Purchase) {
        var updated = purchase
        let before = updated.receipts.count
        updated.receipts.removeAll { $0.id == attachmentID }
        guard updated.receipts.count != before else { return }
        do {
            try model.savePurchase(updated)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func deleteMessage(for purchase: Purchase) -> String {
        let currency = model.accountCurrency(purchase.accountID)
        return switch purchase.kind {
        case .expense:
            "This removes the \(model.money(purchase.total, currency: currency)) charge from \(model.accountName(purchase.accountID)) and any unpaid shares."
        case .income:
            "This removes the \(model.money(purchase.total, currency: currency)) income from \(model.accountName(purchase.accountID))."
        case .transfer:
            "This removes the \(model.money(purchase.total, currency: currency)) transfer from \(model.accountName(purchase.accountID)) to \(purchase.destinationAccountID.map(model.accountName) ?? "Unknown")."
        }
    }
}
