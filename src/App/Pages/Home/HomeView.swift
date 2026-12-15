import Application
import Domain
import SwiftUI

struct HomeView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.scheduleToday) private var today
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedMonth: Date?
    @State private var showingCalendar = false
    @State private var selectedDay: Date?
    @State private var adding = false
    @State private var editingPurchase: Purchase?
    @State private var deletingPurchase: Purchase?
    @State private var errorMessage: String?
    @State private var collecting: OutstandingShare?
    @State private var showingAllShares = false
    @State private var managingSchedules = false

    var body: some View {
        let month = selectedMonth ?? .now
        let summary = model.ledger.summary(in: month, calendar: calendar)
        let outstanding = model.ledger.outstandingShares
        let due = model.ledger.dueQueue(asOf: today, upcomingWindowDays: 0, calendar: calendar).dueNow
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

            Picker("View", selection: $showingCalendar) {
                Text("List").tag(false)
                Text("Calendar").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("home.viewMode")
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)

            if showingCalendar {
                CalendarMonthView(month: month, purchases: summary.purchases, selectedDay: $selectedDay)
                    .listRowInsets(EdgeInsets(top: 10, leading: 6, bottom: 10, trailing: 6))
                    .listRowBackground(Color.financeCard)
            } else if !outstanding.isEmpty {
                collections(outstanding)
            }

            if showingCalendar, let selectedDay {
                let items = summary.purchases.filter { calendar.isDate($0.date, inSameDayAs: selectedDay) }
                if items.isEmpty {
                    Text("No transactions on this day").foregroundStyle(.secondary)
                } else {
                    transactions(items)
                }
            } else if summary.purchases.isEmpty {
                Section {
                    emptyMonth
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } else {
                transactions(summary.purchases)
            }
        }
        .onChange(of: model.ledger.monthInterval(containing: month, calendar: calendar)) { selectedDay = nil }
        .onChange(of: showingCalendar) { selectedDay = nil }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .contentMargins(.bottom, 88, for: .scrollContent)
        .background(Color.financePaper)
        .overlay(alignment: .bottomTrailing) {
            FloatingAddButton(label: "Add transaction", identifier: "home.add") {
                adding = true
            }
            .padding(.trailing, 20)
            .padding(.bottom, 16)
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
                        .foregroundStyle(Color.financeAccent, Color.financeAccent.opacity(0.45))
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
        Section {
            let visible = shares.prefix(showingAllShares ? shares.count : 3)
            ForEach(visible.enumerated(), id: \.element.id) { index, share in
                Button {
                    collecting = share
                } label: {
                    OwedRow(share: share)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(share.name), \(share.title), \(share.date, style: .date), \(privacy.accessibilityAmount(model.money(share.remaining, currency: share.currencyCode))) left")
                .accessibilityHint("Record a repayment")
                .accessibilityIdentifier("home.repay.\(index)")
            }
            if shares.count > 3 {
                Button(showingAllShares ? "Show fewer" : "Show all \(shares.count) shares") {
                    showingAllShares.toggle()
                }
                .frame(maxWidth: .infinity, minHeight: 36)
                .accessibilityIdentifier("home.moreShares")
            }
        } header: {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading))
                : AnyLayout(HStackLayout())
            header {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Owed to you")
                        .foregroundStyle(.primary)
                        .accessibilityAddTraits(.isHeader)
                    Text("All months")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                privacy.amountText(model.money(model.ledger.outstanding))
                    .foregroundStyle(Color.financeAccent)
                    .monospacedDigit()
                    .accessibilityIdentifier("home.owed")
            }
            .font(.title3.bold())
            .textCase(nil)
        }
        .listRowBackground(Color.financeCard)
    }

    private func transactions(_ purchases: [Purchase]) -> some View {
        Section {
            ForEach(purchases.enumerated(), id: \.element.id) { index, item in
                NavigationLink {
                    PurchaseDetailView(purchaseID: item.id)
                } label: {
                    PurchaseRow(item: item)
                        .padding(.vertical, 4)
                }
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
                    .tint(Color.financeAccent)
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
            }
        } header: {
            Text("Transactions")
                .font(.title3.bold())
                .foregroundStyle(.primary)
                .textCase(nil)
                .accessibilityAddTraits(.isHeader)
        }
        .listRowBackground(Color.financeCard)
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
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Color.financeAccent)
                .frame(width: 74, height: 74)
                .background(Color.financeAccent.opacity(0.09), in: Circle())
                .accessibilityHidden(true)
            Text("No transactions this month")
                .font(.title3.bold())
            Text("Log an expense, income, or transfer.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 270)
            if selectedMonth != nil {
                Button("Back to this month") { selectedMonth = nil }
                    .buttonStyle(.registryOutline)
            } else {
                Button("Add transaction") { adding = true }
                    .buttonStyle(.registry)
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

private struct OwedRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let share: OutstandingShare

    var body: some View {
        HStack(spacing: 12) {
            Text(String(share.name.prefix(1)).uppercased())
                .font(.headline)
                .foregroundStyle(Color.financeAccent)
                .frame(width: 40, height: 40)
                .background(Color.financeAccent.opacity(0.1), in: Circle())
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(share.name).font(.headline)
                    Text("\(share.title) · \(share.date, format: .dateTime.month(.abbreviated).day())")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                privacy.amountText(model.money(share.remaining, currency: share.currencyCode)).font(.body.weight(.semibold)).monospacedDigit()
            }
            Image(systemName: "arrow.down.left.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.financeAccent)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct PurchaseRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    let item: Purchase

    var body: some View {
        let date = item.date.formatted(.dateTime.month(.abbreviated).day())
        let currency = model.accountCurrency(item.accountID)
        let amount = item.kind == .expense ? item.netCost : item.total
        let formatted = model.money(amount, currency: currency)
        switch item.kind {
        case .expense:
            let detail = item.shares.isEmpty ? model.accountName(item.accountID) : "\(privacy.mask(model.money(item.total, currency: currency))) split"
            TransactionRow(
                title: Text(item.title),
                subtitle: Text("\(date) · \(detail)")
                    .accessibilityLabel(Text(privacy.hideBalances && !item.shares.isEmpty ? "\(date) · Hidden amount split" : "\(date) · \(detail)")),
                amount: privacy.amountText(formatted),
                systemImage: CategoryCatalog.icon(for: item.category, in: model.ledger, kind: item.kind)
            )
        case .income:
            TransactionRow(
                title: Text(item.title),
                subtitle: Text("\(date) · \(model.accountName(item.accountID))"),
                amount: privacy.amountText("+\(formatted)"),
                systemImage: CategoryCatalog.icon(for: item.category, in: model.ledger, kind: item.kind)
            )
            .registryTone(.positive)
        case .transfer:
            let destination = item.destinationAccountID.map(model.accountName) ?? "Unknown"
            TransactionRow(
                title: Text(item.title),
                subtitle: Text("\(date) · \(model.accountName(item.accountID)) → \(destination)"),
                amount: privacy.amountText(formatted),
                systemImage: "arrow.left.arrow.right"
            )
        }
    }
}
