import Application
import Charts
import Domain
import SwiftUI

struct SpendingBreakdownCard: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case income
        case spending

        var id: String { rawValue }

        var title: String {
            switch self {
            case .spending: "Spending"
            case .income: "Income"
            }
        }

        var headerTitle: String {
            switch self {
            case .spending: "Spending breakdown"
            case .income: "Income breakdown"
            }
        }

        var kind: Purchase.Kind {
            switch self {
            case .spending: .expense
            case .income: .income
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var mode: Mode = .spending
    @State private var expanded: String?
    let month: Date
    let categories: [CategorySpend]
    let total: Int64
    var incomeCategories: [CategorySpend] = []
    var incomeTotal: Int64 = 0

    private var activeCategories: [CategorySpend] {
        mode == .spending ? categories : incomeCategories
    }

    private var activeTotal: Int64 {
        mode == .spending ? total : incomeTotal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(mode.headerTitle)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)

            Picker("Breakdown type", selection: $mode) {
                ForEach(Mode.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("insights.breakdown.mode")

            VStack(spacing: 0) {
                if activeCategories.isEmpty {
                    ContentUnavailableView(
                        mode == .spending ? "No spending this month" : "No income this month",
                        systemImage: "chart.pie",
                        description: Text(
                            mode == .spending
                                ? "Expenses will appear here by category."
                                : "Income will appear here by category."
                        )
                    )
                } else {
                    donut.padding(.vertical, 16)
                    ForEach(activeCategories.enumerated(), id: \.element.id) { index, category in
                        Divider()
                        categoryRow(category, color: color(for: category.parent, at: index))
                        if expanded == category.parent {
                            details(category)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .registrySurface()
        }
        .onChange(of: month) { expanded = nil }
        .onChange(of: mode) { expanded = nil }
        .onChange(of: activeCategories.map(\.parent)) { _, parents in
            if let expanded, !parents.contains(expanded) { self.expanded = nil }
        }
    }

    private func color(for parent: String, at index: Int) -> Color {
        if CategoryCatalog.isUncategorized(parent) {
            return Color(.systemGray)
        }
        let colors: [Color] = [
            .financeAccent, Color(red: 0.91, green: 0.62, blue: 0.22), .indigo,
            Color(red: 0.24, green: 0.68, blue: 0.74), .pink, .purple, .mint, .blue, .orange, .brown
        ]
        return colors[index % colors.count]
    }

    private var donut: some View {
        Chart(activeCategories.enumerated(), id: \.element.id) { index, item in
            SectorMark(
                angle: .value("Share", item.shareOfTotal),
                innerRadius: .ratio(0.72),
                angularInset: activeCategories.count > 1 ? 1.2 : 0
            )
            .cornerRadius(activeCategories.count > 1 ? 4 : 0)
            .foregroundStyle(color(for: item.parent, at: index))
            .opacity(expanded == nil || expanded == item.parent ? 1 : 0.4)
        }
        .chartLegend(.hidden)
        .frame(width: 208, height: 208)
        // Category rows expose the same segments without the chart's automatic numeric values.
        .accessibilityHidden(true)
        .overlay {
            VStack(spacing: 4) {
                Text(mode == .spending ? "Spent" : "Income")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                privacy.amountText(model.money(activeTotal))
                    .font(.title3.bold().monospacedDigit())
                    .accessibilityIdentifier(mode == .spending ? "insights.spent" : "insights.income")
            }
            .frame(width: 132)
            .lineLimit(1)
            .minimumScaleFactor(0.45)
        }
        .frame(maxWidth: .infinity)
    }

    private func categoryRow(_ category: CategorySpend, color: Color) -> some View {
        let open = expanded == category.parent
        let share = category.shareOfTotal.formatted(.percent.precision(.fractionLength(0...1)))
        let amountText = privacy.accessibilityAmount(model.money(category.spent))
        return Button {
            withAnimation(reduceMotion ? nil : .snappy) {
                expanded = open ? nil : category.parent
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: CategoryCatalog.icon(for: category.parent, in: model.ledger, kind: mode.kind))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.primary)
                    .frame(width: 40, height: 40)
                    .background(color.opacity(0.16), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(category.parent).font(.subheadline.weight(.semibold))
                        .lineLimit(2).minimumScaleFactor(0.8)
                    HStack(spacing: 5) {
                        Circle().fill(color).frame(width: 8, height: 8)
                        Text(share)
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                amount(category.spent)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? -180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(category.parent), \(share), \(amountText)")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        .accessibilityHint("Show or hide subcategories and transactions")
        .accessibilityIdentifier("insights.category.\(category.parent)")
    }

    private func details(_ category: CategorySpend) -> some View {
        VStack(spacing: 0) {
            ForEach(category.subcategories) { child in
                NavigationLink {
                    CategoryTransactions(month: month, kind: mode.kind, parent: category.parent, child: child.fullCategory)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: CategoryCatalog.icon(for: child.fullCategory, in: model.ledger, kind: mode.kind))
                            .frame(width: 20)
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(child.name).font(.subheadline.weight(.medium))
                            Text("\(child.shareOfParent, format: .percent.precision(.fractionLength(0...1))) of category")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        amount(child.spent)
                        chevron
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("insights.subcategory.\(child.fullCategory)")
            }
            NavigationLink {
                CategoryTransactions(month: month, kind: mode.kind, parent: category.parent, child: nil)
            } label: {
                HStack {
                    Text(category.transactionCount == 1 ? "View transaction" : "View all \(category.transactionCount) transactions")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.financeAccent)
                    Spacer()
                    chevron
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("insights.transactions.\(category.parent)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
        .padding(.bottom, 12)
        .buttonStyle(.plain)
    }

    private func amount(_ cents: Int64) -> some View {
        privacy.amountText(model.money(cents))
            .font(.subheadline.weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .layoutPriority(1)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}

private struct CategoryTransactions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    let month: Date
    let kind: Purchase.Kind
    let parent: String
    let child: String?

    var body: some View {
        let breakdown = kind == .income
            ? model.ledger.incomeCategoryBreakdown(in: month, calendar: calendar)
            : model.ledger.categoryBreakdown(in: month, calendar: calendar)
        let category = breakdown.first { $0.parent == parent }
        let items = category?.purchases.filter { purchase in
            guard let child else { return true }
            let resolved = category?.entryCategories[purchase.id] ?? purchase.category
            return resolved == child
        } ?? []
        let indexed = Array(items.enumerated())
        let grouped = DatedSection.group(indexed, date: { $0.element.date }, calendar: calendar)
        List {
            ForEach(grouped) { group in
                let dayTotal = daySubtotal(for: group.items, category: category)
                Section {
                    ForEach(group.items, id: \.element.id) { index, purchase in
                        NavigationLink {
                            PurchaseDetailView(purchaseID: purchase.id)
                        } label: {
                            PurchaseRow(item: purchase, showDate: false)
                        }
                        .accessibilityIdentifier("insights.purchase.\(index)")
                    }
                } header: {
                    let prefix = dayTotal > 0 ? (kind == .income ? "+" : "-") : ""
                    let tone: TransactionDateSectionHeader.Tone = dayTotal > 0
                        ? (kind == .income ? .positive : .negative)
                        : .neutral
                    TransactionDateSectionHeader(
                        day: group.day,
                        subtotalText: "\(prefix)\(model.money(dayTotal))",
                        subtotalTone: tone
                    )
                }
                .listRowBackground(Color.financeCard)
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView(
                    kind == .income ? "No matching income" : "No matching expenses",
                    systemImage: "tray"
                )
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .navigationTitle(child == parent ? "No subcategory" : child.flatMap { CategoryCatalog.parse($0).sub } ?? parent)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func daySubtotal(for items: [(offset: Int, element: Purchase)], category: CategorySpend?) -> Int64 {
        let sum = items.reduce(Int128(0)) { partial, item in
            let purchase = item.element
            if let precomputed = category?.entryAmounts[purchase.id] {
                return partial + Int128(precomputed)
            }
            let currency = model.accountCurrency(purchase.accountID)
            let amount: Int64
            if kind == .income {
                amount = purchase.kind == .expense ? purchase.repaymentSurplus : purchase.total
            } else {
                amount = purchase.kind == .expense ? purchase.netCost : purchase.total
            }
            let base = model.ledger.convert(
                amount, from: currency, to: model.currencyCode, on: purchase.date,
                purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal,
                calendar: calendar
            )
            return partial + Int128(base)
        }
        return Int64(clamping: sum)
    }
}
