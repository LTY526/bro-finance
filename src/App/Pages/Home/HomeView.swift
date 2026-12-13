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
                    expenses(summary.purchases)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color.financePaper)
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
            ToolbarItem(placement: .primaryAction) {
                Button("Add expense", systemImage: "plus") { adding = true }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("home.add")
            }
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

    private func expenses(_ purchases: [Purchase]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Expenses")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            LazyVStack(spacing: 0) {
                ForEach(purchases.enumerated(), id: \.element.id) { index, item in
                    if index > 0 { Divider().padding(.leading, 54) }
                    NavigationLink {
                        PurchaseDetailView(purchaseID: item.id)
                    } label: {
                        let date = item.date.formatted(.dateTime.month(.abbreviated).day())
                        let detail = item.shares.isEmpty ? model.accountName(item.accountID) : "\(model.money(item.total)) split"
                        TransactionRow(
                            title: Text(item.title),
                            subtitle: Text("\(date) · \(detail)"),
                            amount: Text(model.money(item.personalShare)),
                            systemImage: ExpenseCategory.icon(for: item.category)
                        )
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

    private var emptyMonth: some View {
        VStack(spacing: 12) {
            Image(systemName: "receipt")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Color.financeAccent)
                .frame(width: 74, height: 74)
                .background(Color.financeAccent.opacity(0.09), in: Circle())
                .accessibilityHidden(true)
            Text("No expenses this month")
                .font(.title3.bold())
            Text("Log a purchase, then split it if someone owes you a share.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 270)
            if selectedMonth != nil {
                Button("Back to this month") { selectedMonth = nil }
                    .buttonStyle(.registryOutline)
            } else {
                Button("Add expense") { adding = true }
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
