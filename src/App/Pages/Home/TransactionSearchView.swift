import Application
import Domain
import SwiftUI

struct TransactionSearchView: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(AppModel.self) private var model
    @Environment(\.calendar) private var calendar
    @State private var filter = TransactionFilter()
    @State private var draft = TransactionFilter()
    @State private var minimum = ""
    @State private var maximum = ""
    @State private var showingBounds = false
    @FocusState private var typing: Bool

    var body: some View {
        let result = model.ledger.searchTransactions(filter, calendar: calendar)
        VStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search transactions", text: $filter.query)
                    .focused($typing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .accessibilityIdentifier("search.input")
                if !filter.query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { filter.query = "" }
                        .labelStyle(.iconOnly)
                }
            }
            .padding(12)
            .background(Color.financeCard, in: RoundedRectangle(cornerRadius: 14))
            .padding(.horizontal)
            chips
            HStack {
                Text("\(result.purchases.count) results")
                Spacer()
                Button("Clear filters") {
                    filter = TransactionFilter(query: filter.query)
                }
            }
            .font(.subheadline)
            .padding(.horizontal)
            HStack {
                metric("Spending", result.totalSpent)
                metric("Income", result.totalIncome)
            }
            .padding(.horizontal)
            List {
                ForEach(result.purchases.enumerated(), id: \.element.id) { index, item in
                    NavigationLink {
                        PurchaseDetailView(purchaseID: item.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            PurchaseRow(item: item)
                            if let tag = item.tags.first {
                                Text("#" + tag + (item.tags.count > 1 ? " +\(item.tags.count - 1)" : ""))
                                    .font(.caption).lineLimit(1)
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .foregroundStyle(Color.financeAccent)
                                    .background(Color.financeAccent.opacity(0.1), in: Capsule())
                            }
                        }
                    }
                    .accessibilityIdentifier("search.result.\(index)")
                }
                .listRowBackground(Color.financeCard)
            }
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if result.purchases.isEmpty {
                    ContentUnavailableView.search(text: filter.query)
                }
            }
        }
        .background(Color.financePaper)
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingBounds) { bounds }
    }

    private func metric(_ title: String, _ cents: Int64) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            privacy.amountText(model.money(cents)).font(.headline.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var categories: [String] {
        let paths = model.ledger.purchases.map(\.category)
        return Set(paths + paths.map { CategoryCatalog.parse($0).parent }).sorted()
    }

    private var chips: some View {
        let tags = model.ledger.allTags
        let account = model.ledger.accounts.first { filter.accountIDs.contains($0.id) }
        let hasBounds = filter.startDate != nil || filter.endDate != nil || filter.minAmount != nil || filter.maxAmount != nil
        let isUncategorizedSelected = filter.category.map { Purchase.isUncategorizedCategory($0) } ?? false
        return ScrollView(.horizontal) {
            HStack {
                Button("All") { filter.kinds = [] }
                    .tint(filter.kinds.isEmpty ? Color.financeAccent : .secondary)
                ForEach(Purchase.Kind.allCases, id: \.self) { kind in
                    Button(kind.rawValue.capitalized) {
                        typing = false
                        filter.kinds = [kind]
                    }
                    .tint(filter.kinds.contains(kind) ? Color.financeAccent : .secondary)
                    .accessibilityIdentifier("search.kind.\(kind.rawValue)")
                }
                Button {
                    typing = false
                    filter.category = isUncategorizedSelected ? nil : Purchase.uncategorizedCategory
                } label: {
                    Label("Uncategorized", systemImage: "questionmark.circle")
                }
                .tint(isUncategorizedSelected ? Color.financeAccent : .secondary)
                .accessibilityAddTraits(isUncategorizedSelected ? .isSelected : [])
                .accessibilityIdentifier("search.uncategorized")
                Menu(account?.name ?? "Account") {
                    Button("All accounts") { filter.accountIDs = [] }
                    ForEach(model.ledger.accounts) { item in
                        Button(item.name + (item.isDeleted ? " (deleted)" : "")) { filter.accountIDs = [item.id] }
                    }
                }
                Menu(filter.category ?? "Category") {
                    Button("All categories") { filter.category = nil }
                    ForEach(categories, id: \.self) { path in
                        Button(path) { filter.category = path }
                    }
                }
                if !tags.isEmpty {
                    Menu(filter.tag.map { "#" + $0 } ?? "Tag") {
                        Button("All tags") { filter.tag = nil }
                        ForEach(tags, id: \.self) { tag in Button("#" + tag) { filter.tag = tag } }
                    }
                }
                Button(hasBounds ? "Dates & amount ✓" : "Dates & amount") {
                    draft = filter
                    minimum = filter.minAmount.map { MoneyInput.edit($0) } ?? ""
                    maximum = filter.maxAmount.map { MoneyInput.edit($0) } ?? ""
                    showingBounds = true
                }
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .padding(.horizontal)
        }
        .scrollIndicators(.hidden)
    }

    private var bounds: some View {
        NavigationStack {
            Form {
                Section("Dates") {
                    dateBound("From", date: $draft.startDate)
                    dateBound("Through", date: $draft.endDate)
                }
                .listRowBackground(Color.financeCard)
                Section("Transaction amount (\(model.currencyCode))") {
                    CalculatorAmountRow(
                        title: "Minimum",
                        currency: model.currencyCode,
                        amountText: $minimum,
                        placeholder: "Any",
                        allowZero: false,
                        allowEmpty: true,
                        identifier: "search.bounds.min"
                    )
                    CalculatorAmountRow(
                        title: "Maximum",
                        currency: model.currencyCode,
                        amountText: $maximum,
                        placeholder: "Any",
                        allowZero: false,
                        allowEmpty: true,
                        identifier: "search.bounds.max"
                    )
                    if invalidAmounts {
                        Text("Enter amounts with up to two decimal places.").foregroundStyle(.red)
                    }
                }
                .listRowBackground(Color.financeCard)
            }
            .scrollContentBackground(.hidden)
            .background(Color.financePaper)
            .navigationTitle("Dates & amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showingBounds = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        draft.minAmount = MoneyInput.parse(minimum)
                        draft.maxAmount = MoneyInput.parse(maximum)
                        filter = draft
                        showingBounds = false
                    }
                    .disabled(invalidAmounts)
                }
            }
        }
    }

    private var invalidAmounts: Bool {
        [minimum, maximum].contains { !$0.isEmpty && MoneyInput.parse($0) == nil }
    }

    @ViewBuilder
    private func dateBound(_ title: String, date: Binding<Date?>) -> some View {
        Toggle(title, isOn: Binding(
            get: { date.wrappedValue != nil },
            set: { date.wrappedValue = $0 ? .now : nil }
        ))
        if date.wrappedValue != nil {
            CalendarDatePickerRow(
                title: "\(title) date",
                selection: Binding(get: { date.wrappedValue ?? .now }, set: { date.wrappedValue = $0 })
            )
        }
    }
}
