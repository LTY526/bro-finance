import Application
import Charts
import Domain
import Foundation
import SwiftUI
import UIKit

struct BalanceHistoryView: View {
    enum DetailTab: String, CaseIterable, Hashable {
        case categories = "Categories"
        case transactions = "Transactions"
    }

    let accountID: UUID?

    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var scheme
    @Environment(\.registryTheme) private var theme

    @State private var granularity: HistoryGranularity = .month
    @State private var selectedMetric: HistoryMetric
    @State private var selectedIndex: Int = 0
    @State private var windowStartIndex: Int = 0
    @State private var scrubbedIndex: Int?
    @State private var detailTab: DetailTab = .categories
    @State private var didInitializeSelection = false

    init(accountID: UUID?) {
        self.accountID = accountID
        _selectedMetric = State(initialValue: accountID == nil ? .netWorth : .balance)
    }

    private var navigationTitleText: String {
        guard let accountID else { return "Net Worth History" }
        if let account = model.ledger.accounts.first(where: { $0.id == accountID }) {
            return "\(account.name) History"
        }
        return "Account History"
    }

    private var positiveColor: Color {
        scheme == .dark ? .mint : Color(red: 0.06, green: 0.61, blue: 0.44)
    }

    private var negativeColor: Color {
        scheme == .dark ? Color(red: 1, green: 0.5, blue: 0.46) : Color(red: 0.91, green: 0.34, blue: 0.31)
    }

    var body: some View {
        let series = model.balanceHistory(
            accountID: accountID,
            granularity: granularity,
            calendar: calendar
        )
        let pointCount = series.points.count
        let clampedSelected = clampedIndex(selectedIndex, count: pointCount)
        let activeIndex = scrubbedIndex.map { clampedIndex($0, count: pointCount) } ?? clampedSelected
        let effectiveWindowStart = clampedWindowStart(
            windowStartIndex,
            count: pointCount,
            windowSize: granularity.windowSize
        )
        let windowEnd = min(pointCount, effectiveWindowStart + granularity.windowSize)
        let visiblePoints = pointCount > 0 ? Array(series.points[effectiveWindowStart..<windowEnd]) : []
        let activePoint = pointCount > 0 ? series.points[activeIndex] : nil
        let previousPoint = activeIndex > 0 && activeIndex < pointCount ? series.points[activeIndex - 1] : nil

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                metricChipBar(metrics: series.availableMetrics)

                if let activePoint {
                    HistoryChartCard(
                        series: series,
                        visiblePoints: visiblePoints,
                        activePoint: activePoint,
                        previousPoint: previousPoint,
                        selectedMetric: selectedMetric,
                        isScrubbing: scrubbedIndex != nil,
                        positiveColor: positiveColor,
                        negativeColor: negativeColor,
                        onScrubChanged: { index in
                            if scrubbedIndex != index {
                                TrayHaptics.shared.selection()
                            }
                            scrubbedIndex = index
                            selectedIndex = index
                        },
                        onScrubEnded: {
                            if let scrubbed = scrubbedIndex {
                                selectedIndex = scrubbed
                            }
                            scrubbedIndex = nil
                        }
                    )

                    HistoryPeriodBar(
                        points: series.points,
                        selectedIndex: clampedSelected,
                        onSelect: { newIndex in
                            selectPeriod(newIndex, count: pointCount, windowSize: granularity.windowSize)
                        }
                    )

                    HistoryFlowSummaryRow(
                        inflows: activePoint.inflows,
                        outflows: activePoint.outflows,
                        currencyCode: series.currencyCode,
                        positiveColor: positiveColor,
                        negativeColor: negativeColor
                    )

                    if series.isMultiCurrencyCombined {
                        fxFootnote
                    }

                    detailSection(for: activePoint, currencyCode: series.currencyCode)
                } else {
                    ContentUnavailableView(
                        "No balance history yet",
                        systemImage: "chart.xyaxis.line",
                        description: Text("Add an account or transaction to track balance history over time.")
                    )
                    .padding(.vertical, 32)
                    .frame(maxWidth: .infinity)
                    .registrySurface()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(Color.financePaper)
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                granularityMenu
            }
        }
        .onAppear {
            if !didInitializeSelection {
                resetSelectionToLatest(count: pointCount, windowSize: granularity.windowSize)
                didInitializeSelection = true
            }
        }
        .onChange(of: granularity) { _, newGranularity in
            let updated = model.balanceHistory(
                accountID: accountID,
                granularity: newGranularity,
                calendar: calendar
            )
            resetSelectionToLatest(count: updated.points.count, windowSize: newGranularity.windowSize)
        }
        .onChange(of: pointCount) { _, newCount in
            if newCount == 0 {
                selectedIndex = 0
                windowStartIndex = 0
                scrubbedIndex = nil
            } else if selectedIndex >= newCount {
                resetSelectionToLatest(count: newCount, windowSize: granularity.windowSize)
            } else {
                ensureVisible(index: selectedIndex, count: newCount, windowSize: granularity.windowSize)
            }
        }
    }

    // MARK: - Toolbar & Controls

    private var granularityMenu: some View {
        Menu {
            ForEach(HistoryGranularity.allCases) { option in
                Button {
                    TrayHaptics.shared.selection()
                    granularity = option
                } label: {
                    if granularity == option {
                        Label(option.title, systemImage: "checkmark")
                    } else {
                        Text(option.title)
                    }
                }
                .accessibilityIdentifier("history.granularity.\(option.rawValue)")
            }
        } label: {
            HStack(spacing: 4) {
                Text(granularity.shortLabel)
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
            }
        }
        .accessibilityLabel("Period range, \(granularity.title)")
        .accessibilityIdentifier("history.granularityMenu")
    }

    private func metricChipBar(metrics: [HistoryMetric]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(metrics) { metric in
                    let isSelected = selectedMetric == metric
                    Button {
                        TrayHaptics.shared.selection()
                        selectedMetric = metric
                    } label: {
                        Text(metric.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isSelected ? theme.onAccent : .primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? Color.financeAccent : Color.financeCard,
                                in: Capsule()
                            )
                            .overlay {
                                if !isSelected {
                                    Capsule().stroke(theme.border, lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("history.metric.\(metric.rawValue)")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var fxFootnote: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(model.ledger.historicalFXMode == .transactionDate
                 ? "Historical combined values use each period’s recorded exchange rates."
                 : "Historical combined values calculated at current exchange rates.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.fxFootnote")
    }

    private func detailSection(for point: HistoryPeriodPoint, currencyCode: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Details", selection: $detailTab) {
                ForEach(DetailTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("history.detailTab")

            switch detailTab {
            case .categories:
                HistoryCategoryBreakdownSection(
                    point: point,
                    currencyCode: currencyCode,
                    positiveColor: positiveColor,
                    negativeColor: negativeColor
                )
            case .transactions:
                HistoryTransactionsSection(point: point)
            }
        }
    }

    // MARK: - Selection & Sliding Viewport Helpers

    private func clampedIndex(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(0, index), count - 1)
    }

    private func clampedWindowStart(_ start: Int, count: Int, windowSize: Int) -> Int {
        let maxStart = max(0, count - windowSize)
        return min(max(0, start), maxStart)
    }

    private func resetSelectionToLatest(count: Int, windowSize: Int) {
        scrubbedIndex = nil
        selectedIndex = max(0, count - 1)
        windowStartIndex = max(0, count - windowSize)
    }

    private func selectPeriod(_ newIndex: Int, count: Int, windowSize: Int) {
        let clamped = clampedIndex(newIndex, count: count)
        TrayHaptics.shared.selection()
        scrubbedIndex = nil
        selectedIndex = clamped
        ensureVisible(index: clamped, count: count, windowSize: windowSize)
    }

    private func ensureVisible(index: Int, count: Int, windowSize: Int) {
        let maxStart = max(0, count - windowSize)
        var nextStart = min(max(0, windowStartIndex), maxStart)
        if index < nextStart {
            nextStart = index
        } else if index >= nextStart + windowSize {
            nextStart = index - windowSize + 1
        }
        windowStartIndex = min(max(0, nextStart), maxStart)
    }
}

// MARK: - Chart Card

private struct HistoryChartCard: View {
    @Environment(PrivacyLock.self) private var privacy

    let series: BalanceHistorySeries
    let visiblePoints: [HistoryPeriodPoint]
    let activePoint: HistoryPeriodPoint
    let previousPoint: HistoryPeriodPoint?
    let selectedMetric: HistoryMetric
    let isScrubbing: Bool
    let positiveColor: Color
    let negativeColor: Color
    let onScrubChanged: (Int) -> Void
    let onScrubEnded: () -> Void

    private var activeValue: Int64 {
        activePoint.value(for: selectedMetric)
    }

    private var deltaCents: Int64? {
        guard let previousPoint else { return nil }
        return Int64(clamping: Int128(activeValue) - Int128(previousPoint.value(for: selectedMetric)))
    }

    private var deltaRate: Double? {
        guard let previousPoint, let delta = deltaCents else { return nil }
        let prev = previousPoint.value(for: selectedMetric)
        guard prev != 0 else { return nil }
        return Double(delta) / Double(abs(prev))
    }

    private var chartColor: Color {
        switch selectedMetric {
        case .netWorth, .balance, .available:
            activeValue < 0 ? negativeColor : Color.financeAccent
        case .debt:
            negativeColor
        case .reserved:
            Color.indigo
        case .cashFlow:
            activeValue < 0 ? negativeColor : positiveColor
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerBlock
            areaChart
        }
        .padding(16)
        .registrySurface()
    }

    private var headerBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(activePoint.fullLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityIdentifier("history.periodLabel")
                Spacer(minLength: 8)
                Text(selectedMetric.title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.financePaper, in: Capsule())
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                privacy.amountText(MoneyInput.display(activeValue, currency: series.currencyCode))
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(activeValue < 0 && selectedMetric != .debt ? negativeColor : .primary)
                    .contentTransition(.numericText())
                    .accessibilityIdentifier("history.headlineValue")

                Spacer(minLength: 4)

                if let delta = deltaCents {
                    deltaPill(delta: delta, rate: deltaRate)
                }
            }
        }
    }

    private func deltaPill(delta: Int64, rate: Double?) -> some View {
        let isPositiveChange: Bool = selectedMetric == .debt ? delta < 0 : delta > 0
        let isNegativeChange: Bool = selectedMetric == .debt ? delta > 0 : delta < 0
        let pillColor: Color = isPositiveChange ? positiveColor : (isNegativeChange ? negativeColor : .secondary)

        let signedAmount = MoneyInput.display(delta, currency: series.currencyCode)
        let prefixedAmount = delta > 0 ? "+\(signedAmount)" : signedAmount
        let maskedAmount = privacy.mask(prefixedAmount)
        let accessibleAmount = privacy.accessibilityAmount(prefixedAmount)

        let displayText: String
        let accessibleText: String
        if let rate, rate.isFinite {
            let pct = formattedSignedPercent(rate)
            displayText = "\(maskedAmount) (\(pct))"
            accessibleText = "\(accessibleAmount), \(pct)"
        } else {
            displayText = maskedAmount
            accessibleText = accessibleAmount
        }

        return Text(displayText)
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(pillColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(pillColor.opacity(0.12), in: Capsule())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityLabel("Change from previous period: \(accessibleText)")
            .accessibilityIdentifier("history.deltaBadge")
    }

    private var areaChart: some View {
        let values = visiblePoints.map { $0.value(for: selectedMetric) }
        // Keep absolute values out of the native chart descriptor while balances are hidden.
        let peak = values.reduce(Int64(1)) { max($0, Int64(clamping: $1.magnitude)) }
        let divisor = privacy.hideBalances ? Double(peak) : 100.0
        let scaledValues = values.map { Double($0) / divisor }
        let minY = scaledValues.min() ?? 0
        let maxY = scaledValues.max() ?? 0
        let span = maxY - minY
        let pad = span > 0 ? span * 0.14 : max(abs(maxY) * 0.2, 1.0)
        let lowerBound = minY < 0 ? minY - pad : max(0, minY - pad)
        let upperBound = maxY + pad
        let baselineY = minY < 0 && maxY > 0 ? 0.0 : lowerBound
        let showZeroLine = (minY < 0 && maxY > 0) || selectedMetric == .cashFlow

        let firstIdx = visiblePoints.first?.index ?? 0
        let lastIdx = visiblePoints.last?.index ?? 0
        let xDomainUpper = max(firstIdx + 1, lastIdx)
        let labelByIndex = Dictionary(uniqueKeysWithValues: visiblePoints.map { ($0.index, $0.label) })
        let xAxisIndices = visibleXAxisIndices(for: visiblePoints)

        let isActiveVisible = visiblePoints.contains { $0.index == activePoint.index }
        let activeScaledY = Double(activeValue) / divisor
        let scrubLabel = "\(activePoint.label) · \(privacy.mask(MoneyInput.display(activeValue, currency: series.currencyCode)))"

        return Chart {
            if showZeroLine {
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(Color.secondary.opacity(0.32))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }

            ForEach(visiblePoints) { point in
                let yVal = Double(point.value(for: selectedMetric)) / divisor
                AreaMark(
                    x: .value("Period", point.index),
                    yStart: .value("Base", baselineY),
                    yEnd: .value(selectedMetric.title, yVal)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(
                    LinearGradient(
                        colors: [chartColor.opacity(0.28), chartColor.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("Period", point.index),
                    y: .value(selectedMetric.title, yVal)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(chartColor)
            }

            if isActiveVisible {
                RuleMark(x: .value("Selected", activePoint.index))
                    .foregroundStyle(Color.secondary.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .annotation(
                        position: .top,
                        spacing: 4,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                    ) {
                        if isScrubbing {
                            Text(scrubLabel)
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.primary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.financeCard, in: Capsule())
                                .overlay(Capsule().stroke(chartColor.opacity(0.45), lineWidth: 1))
                        }
                    }

                PointMark(
                    x: .value("Selected", activePoint.index),
                    y: .value(selectedMetric.title, activeScaledY)
                )
                .symbolSize(68)
                .foregroundStyle(chartColor)
                .annotation(position: .overlay) {
                    Circle()
                        .stroke(Color.financeCard, lineWidth: 2)
                        .frame(width: 10, height: 10)
                }
            }
        }
        .chartLegend(.hidden)
        .chartXScale(domain: firstIdx...xDomainUpper)
        .chartYScale(domain: lowerBound...upperBound)
        .chartXAxis {
            AxisMarks(values: xAxisIndices) { value in
                AxisValueLabel {
                    if let idx = value.as(Int.self), let text = labelByIndex[idx] {
                        Text(text)
                            .font(.caption2)
                            .lineLimit(1)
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
                let resolveIndex: (CGPoint) -> Int? = { location in
                    guard let plotFrame = proxy.plotFrame, !visiblePoints.isEmpty else { return nil }
                    let frame = geo[plotFrame]
                    guard frame.width > 0 else { return nil }
                    let xPos = min(max(0, location.x - frame.origin.x), frame.width)
                    guard let rawX = proxy.value(atX: xPos, as: Double.self) else { return nil }
                    return min(max(firstIdx, Int(rawX.rounded())), lastIdx)
                }

                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        HorizontalChartScrubGesture(
                            onChanged: { location in
                                if let index = resolveIndex(location) {
                                    onScrubChanged(index)
                                }
                            },
                            onEnded: {
                                onScrubEnded()
                            }
                        )
                    )
                    .simultaneousGesture(
                        SpatialTapGesture()
                            .onEnded { value in
                                if let index = resolveIndex(value.location) {
                                    onScrubChanged(index)
                                    onScrubEnded()
                                }
                            }
                    )
            }
        }
        .frame(height: 210)
        .accessibilityRepresentation {
            ForEach(visiblePoints) { point in
                let formatted = privacy.accessibilityAmount(
                    MoneyInput.display(point.value(for: selectedMetric), currency: series.currencyCode)
                )
                Text(point.fullLabel)
                    .accessibilityValue("\(selectedMetric.title) \(formatted)")
            }
        }
        .accessibilityIdentifier("history.chart")
    }

    private func visibleXAxisIndices(for points: [HistoryPeriodPoint]) -> [Int] {
        guard points.count > 5 else { return points.map(\.index) }
        let strideStep = points.count >= 10 ? 3 : 2
        var result: [Int] = []
        for (offset, point) in points.enumerated() {
            if offset == 0 || offset == points.count - 1 || offset.isMultiple(of: strideStep) {
                result.append(point.index)
            }
        }
        return result
    }

    private func formattedSignedPercent(_ rate: Double) -> String {
        let pct = rate * 100
        if abs(pct) < 0.05 { return "0.0%" }
        let text = pct.formatted(.number.precision(.fractionLength(1)))
        return pct > 0 ? "+\(text)%" : "\(text)%"
    }
}

// MARK: - Bottom Period Pill Bar

private struct HistoryPeriodBar: View {
    @Environment(\.registryTheme) private var theme

    let points: [HistoryPeriodPoint]
    let selectedIndex: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button {
                if selectedIndex > 0 {
                    onSelect(selectedIndex - 1)
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .background(Color.financeCard, in: Circle())
                    .overlay(Circle().stroke(theme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(selectedIndex <= 0)
            .opacity(selectedIndex <= 0 ? 0.35 : 1)
            .accessibilityLabel("Previous period")
            .accessibilityIdentifier("history.prevPeriod")

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(points) { point in
                            let isSelected = point.index == selectedIndex
                            Button {
                                onSelect(point.index)
                            } label: {
                                Text(point.label)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(isSelected ? theme.onAccent : .primary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        isSelected ? Color.financeAccent : Color.financeCard,
                                        in: Capsule()
                                    )
                                    .overlay {
                                        if !isSelected {
                                            Capsule().stroke(theme.border, lineWidth: 1)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .id(point.index)
                            .accessibilityLabel(point.fullLabel)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityIdentifier("history.pill.\(point.index)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    proxy.scrollTo(selectedIndex, anchor: .trailing)
                }
                .onChange(of: selectedIndex) { _, newValue in
                    withAnimation(.snappy(duration: 0.25)) {
                        proxy.scrollTo(newValue, anchor: .center)
                    }
                }
                .onChange(of: points.last?.id) { _, _ in
                    proxy.scrollTo(selectedIndex, anchor: .trailing)
                }
            }

            Button {
                if selectedIndex < points.count - 1 {
                    onSelect(selectedIndex + 1)
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 34, height: 34)
                    .background(Color.financeCard, in: Circle())
                    .overlay(Circle().stroke(theme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(selectedIndex >= points.count - 1)
            .opacity(selectedIndex >= points.count - 1 ? 0.35 : 1)
            .accessibilityLabel("Next period")
            .accessibilityIdentifier("history.nextPeriod")
        }
    }
}

// MARK: - Inflows / Outflows Mini Cards

private struct HistoryFlowSummaryRow: View {
    @Environment(PrivacyLock.self) private var privacy

    let inflows: Int64
    let outflows: Int64
    let currencyCode: String
    let positiveColor: Color
    let negativeColor: Color

    var body: some View {
        HStack(spacing: 12) {
            flowCard(
                title: "Inflows",
                amountText: inflows > 0
                    ? "+\(MoneyInput.display(inflows, currency: currencyCode))"
                    : MoneyInput.display(0, currency: currencyCode),
                color: inflows > 0 ? positiveColor : .secondary,
                systemImage: "arrow.down.left",
                identifier: "history.inflows"
            )
            flowCard(
                title: "Outflows",
                amountText: outflows > 0
                    ? "-\(MoneyInput.display(outflows, currency: currencyCode))"
                    : MoneyInput.display(0, currency: currencyCode),
                color: outflows > 0 ? negativeColor : .secondary,
                systemImage: "arrow.up.right",
                identifier: "history.outflows"
            )
        }
    }

    private func flowCard(
        title: String,
        amountText: String,
        color: Color,
        systemImage: String,
        identifier: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            privacy.amountText(amountText)
                .font(.headline.weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .registrySurface()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Category Breakdown Section (Decoupled from Insights netCost)

private struct HistoryCategoryBreakdownSection: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy

    let point: HistoryPeriodPoint
    let currencyCode: String
    let positiveColor: Color
    let negativeColor: Color

    @State private var expandedCategoryID: String?

    var body: some View {
        if point.expenseCategories.isEmpty && point.incomeCategories.isEmpty {
            ContentUnavailableView(
                "No categorized cash flow",
                systemImage: "chart.pie",
                description: Text("Expense and income categories for \(point.fullLabel) will appear here.")
            )
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .registrySurface()
            .accessibilityIdentifier("history.categories.empty")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                if !point.expenseCategories.isEmpty {
                    categoryGroupCard(
                        title: "Expenses",
                        rows: point.expenseCategories,
                        tint: negativeColor,
                        kind: .expense,
                        identifier: "history.categories.expenses"
                    )
                }
                if !point.incomeCategories.isEmpty {
                    categoryGroupCard(
                        title: "Income",
                        rows: point.incomeCategories,
                        tint: positiveColor,
                        kind: .income,
                        identifier: "history.categories.income"
                    )
                }
            }
            .onChange(of: point.id) { _, _ in
                expandedCategoryID = nil
            }
        }
    }

    private func categoryGroupCard(
        title: String,
        rows: [HistoryCategoryRow],
        tint: Color,
        kind: Purchase.Kind,
        identifier: String
    ) -> some View {
        let groupTotal = Int64(clamping: rows.reduce(Int128(0)) { $0 + Int128($1.amount) })
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                privacy.amountText(MoneyInput.display(groupTotal, currency: currencyCode))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(tint)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            ForEach(rows) { row in
                Divider().padding(.leading, 16)
                categoryRowView(row: row, tint: tint, kind: kind)
                if expandedCategoryID == row.id {
                    expandedPurchases(for: row)
                }
            }
        }
        .registrySurface()
        .accessibilityIdentifier(identifier)
    }

    private func categoryRowView(row: HistoryCategoryRow, tint: Color, kind: Purchase.Kind) -> some View {
        let isExpanded = expandedCategoryID == row.id
        let isUncategorized = CategoryCatalog.isUncategorized(row.parent)
        let rowTint: Color = isUncategorized ? Color(.systemGray) : tint
        let shareText = row.shareOfTotal.formatted(.percent.precision(.fractionLength(0...1)))
        let countText = row.transactionCount == 1 ? "1 transaction" : "\(row.transactionCount) transactions"
        let amountFormatted = MoneyInput.display(row.amount, currency: currencyCode)
        let accessibleAmount = privacy.accessibilityAmount(amountFormatted)

        return Button {
            TrayHaptics.shared.selection()
            withAnimation(.snappy(duration: 0.22)) {
                expandedCategoryID = isExpanded ? nil : row.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Image(systemName: CategoryCatalog.icon(for: row.parent, in: model.ledger, kind: kind))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isUncategorized ? Color.secondary : rowTint)
                        .frame(width: 36, height: 36)
                        .background(rowTint.opacity(0.14), in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.parent)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isUncategorized ? Color.secondary : Color.primary)
                            .lineLimit(1)
                        Text(countText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    VStack(alignment: .trailing, spacing: 2) {
                        privacy.amountText(amountFormatted)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(shareText)
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? -180 : 0))
                        .accessibilityHidden(true)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.14))
                        Capsule()
                            .fill(rowTint)
                            .frame(width: max(4, geo.size.width * min(1, max(0, row.shareOfTotal))))
                    }
                }
                .frame(height: 5)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.parent), \(shareText), \(accessibleAmount), \(countText)")
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("history.category.\(kind.rawValue).\(row.parent)")
    }

    private func expandedPurchases(for row: HistoryCategoryRow) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(row.purchases.enumerated()), id: \.element.id) { idx, purchase in
                if idx > 0 {
                    Divider().padding(.leading, 12)
                }
                NavigationLink {
                    PurchaseDetailView(purchaseID: purchase.id)
                } label: {
                    PurchaseRow(item: purchase)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color.financePaper.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }
}

// MARK: - Transactions Section

private struct HistoryTransactionsSection: View {
    let point: HistoryPeriodPoint

    var body: some View {
        if point.purchases.isEmpty {
            ContentUnavailableView(
                "No transactions",
                systemImage: "tray",
                description: Text("Transactions in \(point.fullLabel) will appear here.")
            )
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
            .registrySurface()
            .accessibilityIdentifier("history.transactions.empty")
        } else {
            VStack(spacing: 0) {
                ForEach(Array(point.purchases.enumerated()), id: \.element.id) { index, purchase in
                    if index > 0 {
                        Divider().padding(.leading, 68)
                    }
                    NavigationLink {
                        PurchaseDetailView(purchaseID: purchase.id)
                    } label: {
                        HStack(spacing: 8) {
                            PurchaseRow(item: purchase)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("history.transaction.\(index)")
                }
            }
            .registrySurface()
        }
    }
}

private struct HorizontalChartScrubGesture: UIGestureRecognizerRepresentable {
    var onChanged: (CGPoint) -> Void
    var onEnded: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            let point = context.converter.location(in: .local)
            onChanged(point)
        case .ended, .cancelled, .failed:
            onEnded()
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}
