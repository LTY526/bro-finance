import Application
import Domain
import SwiftUI

struct InsightsView: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar
    @State private var selectedMonth: Date?
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var draft: BudgetDraft?

    var body: some View {
        let month = selectedMonth ?? today
        let insights = model.ledger.monthlyInsights(in: month, asOf: today, calendar: calendar)
        let incomeCategories = model.ledger.incomeCategoryBreakdown(for: insights.summary)
        ScrollView {
            VStack(spacing: 22) {
                InsightsHeader(month: month, summary: insights.summary, selectedMonth: $selectedMonth)
                budgets(insights.budgets)
                SavingsGoalsSection()
                SpendingBreakdownCard(
                    month: month,
                    categories: insights.categories,
                    total: insights.summary.spent,
                    incomeCategories: incomeCategories,
                    incomeTotal: insights.summary.income
                )
                CashFlowCard(month: month)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color.financePaper)
        .navigationTitle("Insights")
        .toolbar {
            if selectedMonth != nil {
                Button("Today") { selectedMonth = nil }
            }
            Button(privacy.hideBalances ? "Show balances" : "Hide balances",
                   systemImage: privacy.hideBalances ? "eye.slash" : "eye") {
                privacy.hideBalances.toggle()
            }
            .accessibilityIdentifier("insights.privacyToggle")
        }
        .onAppear { today = calendar.startOfDay(for: .now) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            today = calendar.startOfDay(for: .now)
        }
        .sheet(item: $draft) { draft in
            BudgetEditorSheet(draft: draft)
        }
    }

    private func budgets(_ progress: [BudgetProgress]) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text("Budgets")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let newBudget = BudgetDraft(ledger: model.ledger, hideBalances: privacy.hideBalances) {
                    Button {
                        draft = newBudget
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            Label("Add budget", systemImage: "plus")
                                .fixedSize()
                            Image(systemName: "plus")
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.financeAccent.opacity(0.1), in: Capsule())
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Add budget")
                    .accessibilityIdentifier("insights.addBudget")
                }
            }
            if progress.isEmpty {
                HStack(spacing: 14) {
                    Image(systemName: "scope")
                        .font(.title2.weight(.medium))
                        .foregroundStyle(Color.financeAccent)
                        .frame(width: 46, height: 46)
                        .background(Color.financeAccent.opacity(0.1), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Set a monthly limit").font(.headline)
                        Text("See how much you can spend each day, overall or by category.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(16)
                .registrySurface()
            }
            ForEach(progress) { item in
                Button {
                    draft = BudgetDraft(ledger: model.ledger, editing: item.budget, hideBalances: privacy.hideBalances)
                } label: {
                    BudgetProgressCard(progress: item)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Edit monthly budget")
                .accessibilityIdentifier("insights.budget.\(item.budget.category ?? "overall")")
            }
        }
    }
}

private struct InsightsHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar
    @Environment(\.registryTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let month: Date
    let summary: MonthSummary
    @Binding var selectedMonth: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                Text(model.ledger.monthLabel(containing: month, calendar: calendar))
                    .font(.headline)
                    .minimumScaleFactor(0.72)
                    .lineLimit(2)
                    .accessibilityIdentifier("insights.month")
                Spacer(minLength: 0)
                HStack(spacing: 0) {
                    step(-1)
                    Divider().frame(height: 16).overlay(.white.opacity(0.18))
                    step(1)
                }
                .background(.white.opacity(0.10), in: Capsule())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Net cash flow")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.78))
                let net = (summary.balance > 0 ? "+" : "") + model.money(summary.balance)
                privacy.amountText(net)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .foregroundStyle(summary.balance > 0 ? Color.financeHeroHighlight : .white)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("insights.net")
            }
            Divider().overlay(.white.opacity(0.18))
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                metric("Income", amount: summary.income, icon: "arrow.down.left", color: Color.financeHeroHighlight)
                metric("Spending", amount: summary.spent, icon: "arrow.up.right",
                       color: Color(red: 1, green: 0.60, blue: 0.54))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background {
            ZStack(alignment: .trailing) {
                Color.financeHeroSurface
                Image(systemName: "chart.bar.xaxis")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.white.opacity(0.045))
                    .frame(width: 184)
                    .offset(x: 36, y: 12)
                    .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous))
        }
    }

    private func step(_ delta: Int) -> some View {
        Button {
            let next = model.ledger.shiftedMonth(from: month, by: delta, calendar: calendar)
            let current = model.ledger.monthInterval(containing: .now, calendar: calendar)
            selectedMonth = next == current.start ? nil : next
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.bold())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(delta < 0 ? "Previous month" : "Next month")
        .accessibilityIdentifier(delta < 0 ? "insights.previous" : "insights.next")
    }

    private func metric(_ title: String, amount: Int64, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon).foregroundStyle(color).accessibilityHidden(true)
                Text(title).foregroundStyle(.white.opacity(0.8))
            }
            .font(.caption.weight(.semibold))
            privacy.amountText(model.money(amount))
                .font(.headline.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct BudgetProgressCard: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let progress: BudgetProgress

    private var status: (text: String, color: Color, fill: Color) {
        let dark = scheme == .dark
        switch progress.alertLevel {
        case .onTrack:
            return ("On track", .financeAccent, .financeAccent)
        case .warning70:
            let amber = Color(red: 0.95, green: 0.68, blue: 0.13)
            return ("70%+", dark ? amber : Color(red: 0.55, green: 0.34, blue: 0.01), amber)
        case .nearLimit90:
            return ("90%+", dark ? .orange : Color(red: 0.72, green: 0.28, blue: 0.02), .orange)
        case .overBudget100:
            let coral = Color(red: 1, green: 0.43, blue: 0.39)
            return ("Over", dark ? coral : Color(red: 0.75, green: 0.16, blue: 0.17), coral)
        }
    }

    var body: some View {
        let category = progress.budget.category
        let title = category ?? "Overall monthly"
        let icon = category.map { CategoryCatalog.icon(for: $0, in: model.ledger, kind: .expense) } ?? "scope"
        let days = progress.remainingDaysIncludingToday
        let spent = model.money(progress.spent)
        let limit = model.money(progress.budget.limit)
        let allowance = model.money(progress.dailyAllowance)
        let state = status
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .frame(width: 34, height: 34)
                    .background(Color.financeAccent.opacity(0.1), in: Circle())
                Text(title)
                    .font(.headline)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                Text(state.text)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(state.color)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(state.fill.opacity(0.14), in: Capsule())
                    .fixedSize()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            let usedAmount = privacy.amountText(spent).font(.title3.bold())
            let limitText = Text("of \(privacy.amountText(limit))").font(.subheadline).foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    usedAmount
                    limitText
                }
                VStack(alignment: .leading, spacing: 2) {
                    usedAmount
                    limitText
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            GeometryReader { proxy in
                Capsule()
                    .fill(.primary.opacity(0.08))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(state.fill)
                            .frame(width: proxy.size.width * min(1, progress.fractionUsed))
                            .animation(reduceMotion ? nil : .smooth, value: progress.fractionUsed)
                    }
            }
            .frame(height: 8)
            HStack(spacing: 6) {
                if days > 0 {
                    Text("\(privacy.amountText(allowance)) / day · \(days)d left")
                } else {
                    Text("Month ended")
                }
                Spacer(minLength: 0)
                Text(progress.fractionUsed, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                    .foregroundStyle(state.color)
                    .fontWeight(.bold)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .padding(16)
        .registrySurface()
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(privacy.accessibilityAmount(spent)) of \(privacy.accessibilityAmount(limit)), \(state.text)")
        .accessibilityValue(days > 0 ? "\(privacy.accessibilityAmount(allowance)) per day, \(days) days left" : "Month ended")
    }
}
