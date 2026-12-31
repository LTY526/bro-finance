import Application
import Domain
import SwiftUI

struct HomeView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.scheduleToday) private var today
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.broListDensity) private var listDensity
    @Environment(\.broTabBarCollapseState) private var tabBarCollapseState
    @State private var selectedMonth: Date?
    @State private var showingCalendar = false
    @State private var selectedDay: Date?
    @State private var adding = false
    @State private var editingPurchase: Purchase?
    @State private var deletingPurchase: Purchase?
    @State private var undoingMovement: GoalMovement?
    @State private var errorMessage: String?
    @State private var collecting: OutstandingShare?
    @State private var showingAllShares = false
    @State private var managingSchedules = false

    var body: some View {
        let month = selectedMonth ?? .now
        let summary = model.ledger.summary(in: month, calendar: calendar)
        let monthMovements = model.ledger.goalMovements(in: month, calendar: calendar)
        let monthRepayments = model.ledger.repayments(in: month, calendar: calendar)
        let feedItems = HomeFeedItem.merged(
            purchases: summary.purchases,
            movements: monthMovements,
            repayments: monthRepayments
        )
        let outstanding = model.ledger.outstandingShares
        let due = model.ledger.dueQueue(asOf: today, upcomingWindowDays: 0, calendar: calendar).dueNow
        let upcoming = model.ledger.upcomingOccurrences(in: month, asOf: today, calendar: calendar)
        List {
            Section {
                SpendingCard(summary: summary, selectedMonth: $selectedMonth, month: month)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if !due.isEmpty {
                Section {
                    DueQueueBanner(items: due, manage: { managingSchedules = true }, onPosted: showMonth)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            if !upcoming.isEmpty {
                Section {
                    UpcomingSchedulesBanner(items: upcoming, manage: { managingSchedules = true })
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }

            Section {
                Picker("View", selection: $showingCalendar) {
                    Text("List").tag(false)
                    Text("Calendar").tag(true)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("home.viewMode")
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            if showingCalendar {
                Section {
                    CalendarMonthView(month: month, purchases: summary.purchases, selectedDay: $selectedDay)
                        .listRowInsets(EdgeInsets(top: 10, leading: 6, bottom: 10, trailing: 6))
                        .listRowBackground(BroColor.card)
                }
            } else if !outstanding.isEmpty {
                collections(outstanding)
            }

            if showingCalendar, let selectedDay {
                let items = feedItems.filter { calendar.isDate($0.date, inSameDayAs: selectedDay) }
                if items.isEmpty {
                    Section {
                        Text("No transactions on this day")
                            .foregroundStyle(.secondary)
                            .listRowBackground(BroColor.card)
                    }
                } else {
                    transactions(items)
                }
            } else if feedItems.isEmpty {
                Section {
                    emptyMonth
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                transactions(feedItems)
            }
        }
        .onChange(of: model.ledger.monthInterval(containing: month, calendar: calendar)) {
            selectedDay = nil
            tabBarCollapseState?.expand()
        }
        .onChange(of: showingCalendar) {
            selectedDay = nil
            tabBarCollapseState?.expand()
        }
        .onAppear {
            tabBarCollapseState?.expand()
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, BroLayoutMetrics.tabBarScrollClearance, for: .scrollContent)
        .broTrackTabBarScroll()
        .background(BroColor.paper)
        .broFloatingActionOverlay {
            BroFloatingActionButton(label: "Add transaction", identifier: "home.add") {
                adding = true
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $managingSchedules) { SchedulesView() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    privacy.hideBalances.toggle()
                } label: {
                    Label(privacy.hideBalances ? "Show balances" : "Hide balances",
                          systemImage: privacy.hideBalances ? "eye.slash" : "eye")
                }
                .accessibilityIdentifier("home.privacyToggle")
                NavigationLink {
                    TransactionSearchView()
                } label: {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("home.search")
            }
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 8) {
                    Image(systemName: "chart.pie.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(BroColor.accent, BroColor.accent.opacity(0.45))
                        .accessibilityHidden(true)
                    Text("bro-finance")
                        .font(.title2.bold())
                        .tracking(-0.8)
                }
                .fixedSize()
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityAddTraits(.isHeader)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .sheet(isPresented: $adding) {
            ExpenseView(purchase: nil, initialDate: selectedDay ?? month) { date in
                showMonth(containing: date)
            }
        }
        .sheet(item: $editingPurchase) { purchase in
            ExpenseView(purchase: purchase) { date in
                showMonth(containing: date)
            }
        }
        .sheet(item: $collecting) { share in
            RepaymentSheet(purchaseID: share.purchaseID, shareID: share.id)
        }
        .alert(
            "Delete this transaction?",
            isPresented: Binding(
                get: { deletingPurchase != nil },
                set: { if !$0 { deletingPurchase = nil } }
            ),
            presenting: deletingPurchase
        ) { purchase in
            Button("Delete", role: .destructive) {
                do {
                    let receiptsToDelete = purchase.receipts
                    try model.deletePurchase(id: purchase.id)
                    ReceiptFileStore.shared.delete(receiptsToDelete)
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
            .accessibilityIdentifier("home.deleteConfirm")
            Button("Cancel", role: .cancel) {}
        } message: { purchase in
            Text(privacy.hideBalances ? "This removes the transaction and any unpaid shares." : deleteMessage(for: purchase))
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
                    errorMessage = error.localizedDescription
                }
            }
            .accessibilityIdentifier("home.undoGoalMovementConfirm")
            Button("Cancel", role: .cancel) {}
        } message: { movement in
            Text(movement.kind == .goalReserve
                ? "This reverses the top-up from \(movement.accountName) and unlocks the reserved amount."
                : "This reverses the withdrawal and reserves the amount back into \(movement.goalName).")
        }
        .alert(
            "Couldn’t update transaction",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func showMonth(containing date: Date) {
        let current = model.ledger.monthInterval(containing: .now, calendar: calendar)
        selectedMonth = (current.start..<current.end).contains(date) ? nil : date
        if selectedDay != nil { selectedDay = calendar.startOfDay(for: date) }
    }

    private func collections(_ shares: [OutstandingShare]) -> some View {
        let visible = Array(shares.prefix(showingAllShares ? shares.count : 3))
        return Section {
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, share in
                Button {
                    collecting = share
                } label: {
                    OwedRow(share: share)
                }
                .buttonStyle(.plain)
                .broTableListRow(density: listDensity)
                .accessibilityLabel("\(share.name), \(share.title), \(share.date, style: .date), \(privacy.accessibilityAmount(model.money(share.remaining, currency: share.currencyCode))) left")
                .accessibilityHint("Record a repayment")
                .accessibilityIdentifier("home.repay.\(index)")
            }
            if shares.count > 3 {
                Button(showingAllShares ? "Show fewer" : "Show all \(shares.count) shares") {
                    showingAllShares.toggle()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(BroColor.accent)
                .frame(maxWidth: .infinity, minHeight: BroLayoutMetrics.minimumHitSize)
                .contentShape(Rectangle())
                .listRowInsets(EdgeInsets(top: 4, leading: listDensity.horizontalPadding, bottom: 4, trailing: listDensity.horizontalPadding))
                .listRowBackground(BroColor.card)
                .accessibilityIdentifier("home.moreShares")
            }
        } header: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Owed to you · All months")
                    .font(BroTypography.sectionHeader)
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                privacy.amountText(model.money(model.ledger.outstanding))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(BroColor.accent)
                    .textCase(nil)
                    .accessibilityIdentifier("home.owed")
            }
        }
    }

    @ViewBuilder
    private func transactions(_ items: [HomeFeedItem]) -> some View {
        let grouped = DatedSection.group(items, date: \.date, calendar: calendar)
        ForEach(grouped) { group in
            let subtotal = dailySubtotal(for: group.items)
            Section {
                ForEach(group.items) { entry in
                    switch entry {
                    case .purchase(let item, let index):
                        NavigationLink {
                            PurchaseDetailView(purchaseID: item.id)
                        } label: {
                            PurchaseRow(item: item, showDate: false)
                        }
                        .broTableListRow(density: listDensity)
                        .accessibilityIdentifier("home.expense.\(index)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if item.repayments.isEmpty {
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    deletingPurchase = item
                                }
                                .accessibilityIdentifier("home.delete.\(index)")
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button("Edit", systemImage: "pencil") {
                                editingPurchase = item
                            }
                            .tint(BroColor.accent)
                            .accessibilityIdentifier("home.edit.\(index)")
                        }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") {
                                editingPurchase = item
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                deletingPurchase = item
                            }
                            .disabled(!item.repayments.isEmpty)
                        }
                    case .goalMovement(let movement, let index):
                        NavigationLink {
                            SavingsGoalDetailView(goalID: movement.goalID)
                        } label: {
                            GoalMovementRow(movement: movement, showDate: false)
                        }
                        .broTableListRow(density: listDensity)
                        .accessibilityIdentifier("home.goalMovement.\(index)")
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if movement.isGoalActive {
                                Button("Undo", systemImage: "arrow.uturn.backward", role: .destructive) {
                                    undoingMovement = movement
                                }
                                .accessibilityIdentifier("home.undoGoalMovement.\(index)")
                            }
                        }
                        .contextMenu {
                            if movement.isGoalActive {
                                Button("Undo movement", systemImage: "arrow.uturn.backward", role: .destructive) {
                                    undoingMovement = movement
                                }
                            }
                        }
                    case .repayment(let repayment, let index):
                        NavigationLink {
                            PurchaseDetailView(purchaseID: repayment.purchaseID)
                        } label: {
                            RepaymentFeedRow(repayment: repayment, showDate: false)
                        }
                        .broTableListRow(density: listDensity)
                        .accessibilityIdentifier("home.repayment.\(index)")
                    }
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

    private func dailySubtotal(for items: [HomeFeedItem]) -> (text: String, tone: TransactionDateSectionHeader.Tone)? {
        var net: Int128 = 0
        var hasCounted = false
        for entry in items {
            guard case .purchase(let item, _) = entry else { continue }
            let currency = model.accountCurrency(item.accountID)
            switch item.kind {
            case .expense:
                let cost = model.ledger.convert(
                    item.netCost, from: currency, to: model.currencyCode, on: item.date,
                    purchaseTotal: item.total, originalCurrency: item.originalCurrency, originalTotal: item.originalTotal,
                    calendar: calendar
                )
                let surplus = model.ledger.convert(
                    item.repaymentSurplus, from: currency, to: model.currencyCode, on: item.date,
                    purchaseTotal: item.total, originalCurrency: item.originalCurrency, originalTotal: item.originalTotal,
                    calendar: calendar
                )
                net += Int128(surplus) - Int128(cost)
                hasCounted = true
            case .income:
                let base = model.ledger.convert(
                    item.total, from: currency, to: model.currencyCode, on: item.date,
                    purchaseTotal: item.total, originalCurrency: item.originalCurrency, originalTotal: item.originalTotal,
                    calendar: calendar
                )
                net += Int128(base)
                hasCounted = true
            case .transfer:
                switch model.ledger.transferAccountingEffect(for: item, calendar: calendar) {
                case .expense(_, let baseAmount):
                    net -= Int128(baseAmount)
                    hasCounted = true
                case .income(let baseAmount):
                    net += Int128(baseAmount)
                    hasCounted = true
                case .neutral:
                    break
                }
            }
        }
        guard hasCounted else { return nil }
        let clamped = Int64(clamping: net)
        if clamped > 0 {
            return ("+\(model.money(clamped))", .positive)
        }
        if clamped < 0 {
            return ("-\(model.money(Int64(clamping: clamped.magnitude)))", .negative)
        }
        return (model.money(0), .neutral)
    }

    private func deleteMessage(for purchase: Purchase) -> String {
        switch purchase.kind {
        case .expense:
            "This removes the \(model.money(purchase.total, currency: model.accountCurrency(purchase.accountID))) charge from \(model.accountName(purchase.accountID)) and any unpaid shares."
        case .income:
            "This removes the \(model.money(purchase.total, currency: model.accountCurrency(purchase.accountID))) income from \(model.accountName(purchase.accountID))."
        case .transfer:
            "This removes the \(model.money(purchase.total, currency: model.accountCurrency(purchase.accountID))) transfer from \(model.accountName(purchase.accountID)) to \(purchase.destinationAccountID.map(model.accountName) ?? "Unknown")."
        }
    }

    private var emptyMonth: some View {
        VStack(spacing: 12) {
            Image(systemName: "receipt")
                .font(.largeTitle.weight(.medium))
                .foregroundStyle(BroColor.accent)
                .frame(width: 74, height: 74)
                .background(BroColor.accent.opacity(0.09), in: Circle())
                .accessibilityHidden(true)
            Text("No transactions this month")
                .font(.title3.bold())
            Text("Log an expense, income, or transfer.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 270)
            if selectedMonth != nil {
                Button("Back to this month") { selectedMonth = nil }
                    .buttonStyle(.broOutline)
            } else {
                Button("Add transaction") { adding = true }
                    .buttonStyle(.bro)
                    .controlSize(.large)
                    .padding(.top, 6)
                    .accessibilityIdentifier("home.firstExpense")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
    }
}

private enum HomeFeedItem: Identifiable {
    enum ID: Hashable {
        case purchase(UUID)
        case goalMovement(UUID)
        case repayment(UUID)
    }

    case purchase(Purchase, index: Int)
    case goalMovement(GoalMovement, index: Int)
    case repayment(HomeRepayment, index: Int)

    var id: ID {
        switch self {
        case .purchase(let item, _): .purchase(item.id)
        case .goalMovement(let item, _): .goalMovement(item.id)
        case .repayment(let item, _): .repayment(item.id)
        }
    }

    var date: Date {
        switch self {
        case .purchase(let item, _): item.date
        case .goalMovement(let item, _): item.date
        case .repayment(let item, _): item.date
        }
    }

    private var sortID: String {
        switch self {
        case .purchase(let item, _): item.id.uuidString
        case .goalMovement(let item, _): item.id.uuidString
        case .repayment(let item, _): item.id.uuidString
        }
    }

    static func merged(
        purchases: [Purchase],
        movements: [GoalMovement],
        repayments: [HomeRepayment] = []
    ) -> [Self] {
        var combined: [Self] = purchases.enumerated().map { .purchase($0.element, index: $0.offset) }
        combined.append(contentsOf: movements.enumerated().map { .goalMovement($0.element, index: $0.offset) })
        combined.append(contentsOf: repayments.enumerated().map { .repayment($0.element, index: $0.offset) })
        return combined.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.sortID > rhs.sortID
        }
    }
}

private struct RepaymentFeedRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.broTheme) private var theme
    @Environment(\.broListDensity) private var density
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var roomyDiameter: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var compactDiameter: CGFloat = 36

    let repayment: HomeRepayment
    var showDate: Bool = false

    private var diameter: CGFloat {
        density == .roomy ? roomyDiameter : compactDiameter
    }

    private var formattedAmount: String {
        MoneyInput.display(repayment.amount, currency: repayment.currencyCode)
    }

    private var formattedDate: String {
        repayment.date.formatted(.dateTime.month(.abbreviated).day())
    }

    private var detailText: String {
        let base = "\(repayment.friendName) → \(repayment.accountName)"
        return showDate ? "\(formattedDate) · \(base)" : base
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: density.iconToTextGap) {
                    HStack(alignment: .top, spacing: density.iconToTextGap) {
                        iconView
                        labelsView
                    }
                    amountView
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: density.iconToTextGap) {
                    iconView
                    labelsView
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .layoutPriority(0)
                    amountView
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(repayment.purchaseTitle), Repayment from \(repayment.friendName) into \(repayment.accountName), \(formattedDate), \(privacy.accessibilityAmount("+\(formattedAmount)"))")
    }

    private var iconView: some View {
        Image(systemName: "arrow.down.left")
            .font(.body.weight(.semibold))
            .foregroundStyle(BroColor.accent)
            .frame(width: diameter, height: diameter)
            .background(BroColor.accent.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
    }

    private var labelsView: some View {
        VStack(alignment: .leading, spacing: theme.metrics.compactSpacing / 2) {
            Text(repayment.purchaseTitle)
                .font(.body.weight(.medium))
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    BroStatusPill("Repaid")
                    Text(detailText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                HStack(spacing: 6) {
                    BroStatusPill("Repaid")
                    Text(detailText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    private var amountView: some View {
        privacy.amountText("+\(formattedAmount)")
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(.secondary)
    }
}

private struct OwedRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.broListDensity) private var density
    @Environment(\.dynamicTypeSize) private var typeSize
    let share: OutstandingShare

    var body: some View {
        HStack(spacing: density.iconToTextGap) {
            Text(String(share.name.prefix(1)).uppercased())
                .font(.headline)
                .foregroundStyle(BroColor.accent)
                .frame(width: density.iconSize, height: density.iconSize)
                .background(BroColor.accent.opacity(0.1), in: Circle())
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(share.name)
                        .font(.body.weight(.medium))
                        .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
                    Text("\(share.title) · \(share.date, format: .dateTime.month(.abbreviated).day())")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: typeSize.isAccessibilitySize)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                privacy.amountText(model.money(share.remaining, currency: share.currencyCode))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
            }
            Image(systemName: "arrow.down.left.circle.fill")
                .font(.title2)
                .foregroundStyle(BroColor.accent)
        }
        .contentShape(Rectangle())
    }
}

struct PurchaseRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    let item: Purchase
    var showDate: Bool = true

    private func subtitleText(date: String, detail: String) -> String {
        showDate ? "\(date) · \(detail)" : detail
    }

    var body: some View {
        let date = item.date.formatted(.dateTime.month(.abbreviated).day())
        let currency = model.accountCurrency(item.accountID)
        let amount = item.kind == .expense ? item.netCost : item.total
        let formatted = model.money(amount, currency: currency)
        switch item.kind {
        case .expense:
            let detail = item.shares.isEmpty ? model.accountName(item.accountID) : "\(privacy.mask(model.money(item.total, currency: currency))) split"
            let accessibleDetail = privacy.hideBalances && !item.shares.isEmpty ? "Hidden amount split" : detail
            VStack(alignment: .leading, spacing: 4) {
                TransactionRow(
                    title: Text(item.title),
                    subtitle: Text(subtitleText(date: date, detail: detail))
                        .accessibilityLabel(Text(subtitleText(date: date, detail: accessibleDetail))),
                    amount: privacy.amountText(amount > 0 ? "-\(formatted)" : formatted),
                    systemImage: CategoryCatalog.icon(for: item.category, in: model.ledger, kind: item.kind)
                )
                .broTone(amount > 0 ? .negative : .neutral)
                if item.isUncategorized {
                    uncategorizedBadge
                }
            }
        case .income:
            VStack(alignment: .leading, spacing: 4) {
                TransactionRow(
                    title: Text(item.title),
                    subtitle: Text(subtitleText(date: date, detail: model.accountName(item.accountID))),
                    amount: privacy.amountText("+\(formatted)"),
                    systemImage: CategoryCatalog.icon(for: item.category, in: model.ledger, kind: item.kind)
                )
                .broTone(.positive)
                if item.isUncategorized {
                    uncategorizedBadge
                }
            }
        case .transfer:
            let destination = item.destinationAccountID.map(model.accountName) ?? "Unknown"
            let effect = model.ledger.transferAccountingEffect(for: item)
            switch effect {
            case .expense(let category, _):
                TransactionRow(
                    title: Text(item.title),
                    subtitle: Text(subtitleText(date: date, detail: "\(model.accountName(item.accountID)) → \(destination) · \(category)")),
                    amount: privacy.amountText("-\(formatted)"),
                    systemImage: CategoryCatalog.icon(for: category, in: model.ledger, kind: .expense)
                )
                .broTone(.negative)
            case .income:
                let destCurrency = item.destinationAccountID.map(model.accountCurrency) ?? currency
                let credited = item.destinationTotal ?? item.total
                let incomeFormatted = model.money(credited, currency: destCurrency)
                TransactionRow(
                    title: Text(item.title),
                    subtitle: Text(subtitleText(date: date, detail: "\(model.accountName(item.accountID)) → \(destination)")),
                    amount: privacy.amountText("+\(incomeFormatted)"),
                    systemImage: "arrow.left.arrow.right"
                )
                .broTone(.positive)
            case .neutral:
                TransactionRow(
                    title: Text(item.title),
                    subtitle: Text(subtitleText(date: date, detail: "\(model.accountName(item.accountID)) → \(destination)")),
                    amount: privacy.amountText(formatted),
                    systemImage: "arrow.left.arrow.right"
                )
            }
        }
    }

    private var uncategorizedBadge: some View {
        BroStatusPill("Uncategorized", systemImage: "questionmark.circle", tint: BroColor.statusNeutral)
            .padding(.leading, 52)
            .accessibilityIdentifier("purchaseRow.uncategorizedBadge")
    }
}
