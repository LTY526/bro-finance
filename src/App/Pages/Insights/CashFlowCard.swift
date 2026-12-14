import Application
import Charts
import SwiftUI

struct CashFlowCard: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme
    @State private var months = 6
    let month: Date

    private var incomeColor: Color {
        scheme == .dark ? .mint : Color(red: 0.06, green: 0.61, blue: 0.44)
    }

    private var spendingColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    var body: some View {
        let points = model.ledger.cashFlowTrend(endingIn: month, months: months, calendar: calendar)
        let net = Int64(clamping: points.reduce(Int128(0)) { $0 + Int128($1.net) })
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Cash flow")
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("Period", selection: $months) {
                    Text("6M").tag(6)
                    Text("12M").tag(12)
                }
                .pickerStyle(.segmented)
                .frame(width: 132)
                .accessibilityIdentifier("insights.trendPeriod")
            }
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    legend("Income", color: incomeColor)
                    legend("Spending", color: spendingColor)
                    Spacer(minLength: 0)
                    Text(model.currencyCode).foregroundStyle(.secondary)
                }
                .font(.caption.weight(.medium))

                if points.contains(where: { $0.spent > 0 || $0.income > 0 }) {
                    chart(points)
                } else {
                    ContentUnavailableView("No cash flow yet", systemImage: "chart.bar.xaxis",
                                           description: Text("Income and spending will appear here."))
                }
                Divider()
                HStack {
                    Text("\(months)-month net")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    privacy.amountText((net > 0 ? "+" : "") + model.money(net))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(net < 0 ? spendingColor : Color.financeAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .accessibilityIdentifier("insights.trendNet")
                }
            }
            .padding(16)
            .registrySurface()
        }
    }

    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title)
        }
    }

    private func chart(_ points: [MonthlyCashFlowPoint]) -> some View {
        let labels = points.enumerated().compactMap { index, point in
            months == 6 || !index.isMultiple(of: 2) ? point.label : nil
        }
        // Keep absolute values out of the native chart descriptor while balances are hidden.
        let peak = points.reduce(Int64(1)) { max($0, $1.income, $1.spent) }
        let divisor = privacy.hideBalances ? Double(peak) : 100
        return Chart(points) { point in
            BarMark(x: .value("Month", point.label), y: .value("Amount", Double(point.income) / divisor))
                .position(by: .value("Flow", "Income"))
                .foregroundStyle(incomeColor)
                .cornerRadius(3)
            BarMark(x: .value("Month", point.label), y: .value("Amount", Double(point.spent) / divisor))
                .position(by: .value("Flow", "Spending"))
                .foregroundStyle(spendingColor)
                .cornerRadius(3)
        }
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: labels) { value in
                AxisValueLabel {
                    if let label = value.as(String.self) {
                        Text(label).font(.caption2)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
                AxisValueLabel {
                    if let tick = value.as(Double.self) {
                        privacy.amountText(tick.formatted(.number.notation(.compactName)))
                            .font(.caption2.monospacedDigit())
                    }
                }
            }
        }
        .frame(height: 180)
        .accessibilityRepresentation {
            ForEach(points) { point in
                let income = privacy.accessibilityAmount(model.money(point.income))
                let spent = privacy.accessibilityAmount(model.money(point.spent))
                Text(model.ledger.monthLabel(containing: point.monthStart, calendar: calendar))
                    .accessibilityValue("Income \(income), spending \(spent)")
            }
        }
    }
}
