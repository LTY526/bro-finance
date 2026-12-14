import Application
import Domain
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedMonth: Date?
    @State private var adding = false
    @State private var collecting: OutstandingShare?
    @State private var showingAllShares = false

    var body: some View {
        let month = selectedMonth ?? .now
        let summary = model.ledger.summary(in: month, calendar: calendar)
        let outstanding = model.ledger.outstandingShares
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                SpendingCard(summary: summary, selectedMonth: $selectedMonth, month: month)
                if !outstanding.isEmpty {
                    collections(outstanding)
                }
                if summary.purchases.isEmpty {
                    emptyMonth
                } else {
                    transactions(summary.purchases)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 96)
        }
        .background(Color.financePaper)
        .overlay(alignment: .bottomTrailing) {
            FloatingAddButton(label: "Add transaction", identifier: "home.add") {
                adding = true
            }
            .padding(.trailing, 20)
            .padding(.bottom, 16)
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
            ExpenseView(purchase: nil, initialDate: month) { date in
                selectedMonth = calendar.isDate(date, equalTo: .now, toGranularity: .month) ? nil : date
            }
        }
        .sheet(item: $collecting) { share in
            RepaymentSheet(purchaseID: share.purchaseID, shareID: share.id)
        }
    }

    private func collections(_ shares: [OutstandingShare]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            let header = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading))
                : AnyLayout(HStackLayout())
            header {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Owed to you")
                        .accessibilityAddTraits(.isHeader)
                    Text("All months")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(model.money(model.ledger.outstanding))
                    .foregroundStyle(Color.financeAccent)
                    .monospacedDigit()
                    .accessibilityIdentifier("home.owed")
            }
            .font(.title3.bold())

            VStack(spacing: 0) {
                let visible = shares.prefix(showingAllShares ? shares.count : 3)
                ForEach(visible.enumerated(), id: \.element.id) { index, share in
                    if index > 0 { Divider().padding(.leading, 54) }
                    Button {
                        collecting = share
                    } label: {
                        OwedRow(share: share)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(share.name), \(share.title), \(share.date, style: .date), \(model.money(share.remaining)) left")
                    .accessibilityHint("Record a repayment")
                    .accessibilityIdentifier("home.repay.\(index)")
                }
                if shares.count > 3 {
                    Divider()
                    Button(showingAllShares ? "Show fewer" : "Show all \(shares.count) shares") {
                        showingAllShares.toggle()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("home.moreShares")
                }
            }
            .padding(.horizontal, 16)
            .registrySurface()
        }
    }

    private func transactions(_ purchases: [Purchase]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Transactions")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            LazyVStack(spacing: 0) {
                ForEach(purchases.enumerated(), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading, 54) }
                    NavigationLink {
                        PurchaseDetailView(purchaseID: item.id)
                    } label: {
                        transactionRow(for: item)
                            .padding(.vertical, 15)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home.expense.\(index)")
                }
            }
            .padding(.horizontal, 16)
            .registrySurface()
        }
    }

    @ViewBuilder
    private func transactionRow(for item: Purchase) -> some View {
        let date = item.date.formatted(.dateTime.month(.abbreviated).day())
        switch item.kind {
        case .expense:
            let detail = item.shares.isEmpty ? model.accountName(item.accountID) : "\(model.money(item.total)) split"
            TransactionRow(
                title: Text(item.title),
                subtitle: Text("\(date) · \(detail)"),
                amount: Text(model.money(item.personalShare)),
                systemImage: CategoryCatalog.icon(for: item.category)
            )
        case .income:
            TransactionRow(
                title: Text(item.title),
                subtitle: Text("\(date) · \(model.accountName(item.accountID))"),
                amount: Text("+\(model.money(item.total))"),
                systemImage: CategoryCatalog.icon(for: item.category)
            )
            .registryTone(.positive)
        case .transfer:
            let destination = item.destinationAccountID.map(model.accountName) ?? "Unknown"
            TransactionRow(
                title: Text(item.title),
                subtitle: Text("\(date) · \(model.accountName(item.accountID)) → \(destination)"),
                amount: Text(model.money(item.total)),
                systemImage: "arrow.left.arrow.right"
            )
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
                Text(model.money(share.remaining)).font(.body.weight(.semibold)).monospacedDigit()
            }
            Image(systemName: "arrow.down.left.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.financeAccent)
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
    }
}
