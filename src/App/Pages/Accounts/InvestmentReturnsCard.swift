import Application
import Charts
import Domain
import Foundation
import SwiftUI

enum InvestmentFormat {
    static func signedMoney(_ cents: Int64, currency: String, locale: Locale = .current) -> String {
        let formatted = MoneyInput.display(cents, currency: currency, locale: locale)
        return cents > 0 ? "+\(formatted)" : formatted
    }

    static func signedPercent(_ rate: Double?, locale: Locale = .current) -> String {
        guard let rate, rate.isFinite else { return "—" }
        let percent = rate * 100
        if abs(percent) < 0.005 {
            return "0.00%"
        }
        let formatted = percent.formatted(.number.locale(locale).precision(.fractionLength(2)))
        return percent > 0 ? "+\(formatted)%" : "\(formatted)%"
    }

    static func shortDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}

struct InvestmentReturnsCard: View {
    enum Cadence: String, CaseIterable, Hashable {
        case monthly = "Monthly"
        case yearly = "Yearly"
    }

    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.colorScheme) private var scheme

    let summary: InvestmentAccountSummary
    let onUpdateValue: () -> Void

    @State private var cadence: Cadence = .monthly
    @State private var selectedPeriodID: String?

    private var positiveColor: Color {
        scheme == .dark ? .mint : Color(red: 0.06, green: 0.61, blue: 0.44)
    }

    private var negativeColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    private var activePeriods: [InvestmentReturnPeriod] {
        cadence == .monthly ? summary.monthlyPeriods : summary.yearlyPeriods
    }

    private var selectedPeriod: InvestmentReturnPeriod? {
        guard let selectedPeriodID else { return nil }
        return activePeriods.first(where: { $0.id == selectedPeriodID })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerRow
            if let period = selectedPeriod {
                inspectionBanner(for: period)
            }
            chartSection
            kpiGrid
            updateValueButton
        }
        .padding(.vertical, 6)
        .onChange(of: cadence) { _, _ in
            selectedPeriodID = nil
        }
    }

    private var headerRow: some View {
        HStack(spacing: 10) {
            Text("Returns")
                .font(.headline.bold())
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Picker("Cadence", selection: $cadence) {
                ForEach(Cadence.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 164)
            .accessibilityIdentifier("investment.returns.cadence")
        }
    }

    private func inspectionBanner(for period: InvestmentReturnPeriod) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(period.fullLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                if period.hasUpdates {
                    HStack(spacing: 6) {
                        privacy.amountText(InvestmentFormat.signedMoney(period.gainCents, currency: summary.currencyCode))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(gainColor(for: period.gainCents))
                        Text("· \(period.updateCount) \(period.updateCount == 1 ? "update" : "updates")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("No updates")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Button {
                selectedPeriodID = nil
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Clear selected period")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.financePaper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityIdentifier("investment.returns.selectedPeriod")
    }

    @ViewBuilder
    private var chartSection: some View {
        if summary.valuations.isEmpty {
            ContentUnavailableView(
                "No valuations yet",
                systemImage: "chart.bar.xaxis",
                description: Text("Update your value anytime to track market gains and return rate.")
            )
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        } else {
            returnsChart(activePeriods)
        }
    }

    private func returnsChart(_ periods: [InvestmentReturnPeriod]) -> some View {
        let labelLookup = Dictionary(uniqueKeysWithValues: periods.map { ($0.id, $0.label) })
        let visibleIDs: [String] = periods.enumerated().compactMap { index, period in
            cadence == .yearly || !index.isMultiple(of: 2) ? period.id : nil
        }
        // Keep absolute values out of the native chart descriptor while balances are hidden.
        let peak = periods.reduce(Int64(1)) { max($0, Int64(clamping: $1.gainCents.magnitude)) }
        let divisor = privacy.hideBalances ? Double(peak) : 100.0

        return Chart {
            RuleMark(y: .value("Zero", 0))
                .foregroundStyle(Color.secondary.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1))

            ForEach(periods) { period in
                BarMark(
                    x: .value("Period", period.id),
                    y: .value("Return", Double(period.gainCents) / divisor)
                )
                .foregroundStyle(barColor(for: period))
                .cornerRadius(3)
                .opacity(selectedPeriodID == nil || selectedPeriodID == period.id ? 1.0 : 0.4)
            }
        }
        .chartLegend(.hidden)
        .chartXAxis {
            AxisMarks(values: visibleIDs) { value in
                AxisValueLabel {
                    if let id = value.as(String.self), let label = labelLookup[id] {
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
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let plotFrame = proxy.plotFrame else { return }
                        let origin = geo[plotFrame].origin
                        let xPos = location.x - origin.x
                        guard xPos >= 0, xPos <= geo[plotFrame].width else { return }
                        if let tappedID = proxy.value(atX: xPos, as: String.self),
                           periods.contains(where: { $0.id == tappedID }) {
                            TrayHaptics.shared.selection()
                            selectedPeriodID = selectedPeriodID == tappedID ? nil : tappedID
                        }
                    }
            }
        }
        .frame(height: 170)
        .accessibilityRepresentation {
            ForEach(periods) { period in
                let gainText = period.hasUpdates
                    ? privacy.accessibilityAmount(InvestmentFormat.signedMoney(period.gainCents, currency: summary.currencyCode))
                    : "No updates"
                Text(period.fullLabel)
                    .accessibilityValue(gainText)
            }
        }
        .accessibilityIdentifier("investment.returns.chart")
    }

    private var kpiGrid: some View {
        let columns = [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]
        return LazyVGrid(columns: columns, spacing: 8) {
            kpiTile(
                title: "Total gain",
                value: privacy.amountText(InvestmentFormat.signedMoney(summary.totalGainCents, currency: summary.currencyCode)),
                color: gainColor(for: summary.totalGainCents),
                identifier: "investment.kpi.totalGain"
            )
            kpiTile(
                title: "Total return",
                value: Text(InvestmentFormat.signedPercent(summary.totalReturnRate)),
                color: rateColor(for: summary.totalReturnRate),
                identifier: "investment.kpi.totalReturn"
            )
            kpiTile(
                title: "Avg / month",
                value: summary.averageMonthlyGainCents.map {
                    privacy.amountText(InvestmentFormat.signedMoney($0, currency: summary.currencyCode))
                } ?? Text("—"),
                color: summary.averageMonthlyGainCents.map(gainColor(for:)) ?? .secondary,
                identifier: "investment.kpi.avgMonth"
            )
            kpiTile(
                title: "Last updated",
                value: Text(summary.latestValuation.map { InvestmentFormat.shortDate($0.valuation.date) } ?? "Never"),
                color: .primary,
                identifier: "investment.kpi.lastUpdated"
            )
        }
    }

    private func kpiTile(title: String, value: Text, color: Color, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            value
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.financePaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private var updateValueButton: some View {
        Button {
            TrayHaptics.shared.selection()
            onUpdateValue()
        } label: {
            Label("Update Value", systemImage: "chart.line.uptrend.xyaxis")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.registry)
        .accessibilityIdentifier("investment.updateValue")
    }

    private func barColor(for period: InvestmentReturnPeriod) -> Color {
        guard period.hasUpdates else { return Color.secondary.opacity(0.22) }
        return gainColor(for: period.gainCents)
    }

    private func gainColor(for gainCents: Int64) -> Color {
        if gainCents > 0 { return positiveColor }
        if gainCents < 0 { return negativeColor }
        return .secondary
    }

    private func rateColor(for rate: Double?) -> Color {
        guard let rate else { return .secondary }
        if rate > 0 { return positiveColor }
        if rate < 0 { return negativeColor }
        return .secondary
    }
}

struct InvestmentValuationRow: View {
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.colorScheme) private var scheme

    let item: ResolvedInvestmentValuation
    let currencyCode: String

    private var positiveColor: Color {
        scheme == .dark ? .mint : Color(red: 0.06, green: 0.61, blue: 0.44)
    }

    private var negativeColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    private var gainColor: Color {
        if item.gainCents > 0 { return positiveColor }
        if item.gainCents < 0 { return negativeColor }
        return .secondary
    }

    private var noteText: String {
        let trimmed = item.valuation.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Valuation update" : trimmed
    }

    private var gainDisplayText: String {
        let signed = privacy.mask(InvestmentFormat.signedMoney(item.gainCents, currency: currencyCode))
        if let rate = item.returnRate {
            return "\(signed) (\(InvestmentFormat.signedPercent(rate)))"
        }
        return signed
    }

    private var gainAccessibilityText: String {
        let signed = privacy.accessibilityAmount(InvestmentFormat.signedMoney(item.gainCents, currency: currencyCode))
        if let rate = item.returnRate {
            return "\(signed), \(InvestmentFormat.signedPercent(rate))"
        }
        return signed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(InvestmentFormat.shortDate(item.valuation.date))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                privacy.amountText(MoneyInput.display(item.valuation.valueCents, currency: currencyCode))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(noteText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(gainDisplayText)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(gainColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .accessibilityLabel(gainAccessibilityText)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
