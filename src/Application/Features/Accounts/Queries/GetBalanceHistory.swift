import Domain
import Foundation

public enum HistoryGranularity: String, CaseIterable, Identifiable, Sendable, Equatable {
    case week
    case month
    case year

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .week: "W"
        case .month: "M"
        case .year: "Y"
        }
    }

    public var title: String {
        switch self {
        case .week: "Weekly"
        case .month: "Monthly"
        case .year: "Yearly"
        }
    }

    public var windowSize: Int {
        switch self {
        case .week: 12
        case .month: 12
        case .year: 5
        }
    }

    fileprivate var maxPeriods: Int {
        switch self {
        case .week: 520
        case .month: 240
        case .year: 50
        }
    }
}

public enum HistoryMetric: String, CaseIterable, Identifiable, Sendable, Equatable {
    case netWorth
    case balance
    case available
    case debt
    case reserved
    case cashFlow

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .netWorth: "Net Worth"
        case .balance: "Balance"
        case .available: "Available"
        case .debt: "Debt"
        case .reserved: "Reserved"
        case .cashFlow: "Cash Flow"
        }
    }

    public static func metrics(forAccountID accountID: UUID?) -> [HistoryMetric] {
        if accountID == nil {
            [.netWorth, .available, .debt, .cashFlow]
        } else {
            [.balance, .available, .reserved, .cashFlow]
        }
    }
}

public struct HistoryCategoryRow: Identifiable, Sendable, Equatable {
    public var id: String { "\(kind.rawValue):\(parent)" }
    public let kind: Purchase.Kind
    public let parent: String
    public let amount: Int64
    public let shareOfTotal: Double
    public let transactionCount: Int
    public let purchases: [Purchase]

    public init(
        kind: Purchase.Kind,
        parent: String,
        amount: Int64,
        shareOfTotal: Double,
        transactionCount: Int,
        purchases: [Purchase]
    ) {
        self.kind = kind
        self.parent = parent
        self.amount = amount
        self.shareOfTotal = shareOfTotal
        self.transactionCount = transactionCount
        self.purchases = purchases
    }
}

public struct HistoryPeriodPoint: Identifiable, Sendable, Equatable {
    public let id: String
    public let index: Int
    public let interval: DateInterval
    public let label: String
    public let fullLabel: String
    public let primaryValue: Int64
    public let availableValue: Int64
    public let secondaryValue: Int64
    public let inflows: Int64
    public let outflows: Int64
    public let expenseCategories: [HistoryCategoryRow]
    public let incomeCategories: [HistoryCategoryRow]
    public let purchases: [Purchase]

    public var cashFlow: Int64 {
        Int64(clamping: Int128(inflows) - Int128(outflows))
    }

    public func value(for metric: HistoryMetric) -> Int64 {
        switch metric {
        case .netWorth, .balance: primaryValue
        case .available: availableValue
        case .debt, .reserved: secondaryValue
        case .cashFlow: cashFlow
        }
    }

    public init(
        id: String,
        index: Int,
        interval: DateInterval,
        label: String,
        fullLabel: String,
        primaryValue: Int64,
        availableValue: Int64,
        secondaryValue: Int64,
        inflows: Int64,
        outflows: Int64,
        expenseCategories: [HistoryCategoryRow],
        incomeCategories: [HistoryCategoryRow],
        purchases: [Purchase]
    ) {
        self.id = id
        self.index = index
        self.interval = interval
        self.label = label
        self.fullLabel = fullLabel
        self.primaryValue = primaryValue
        self.availableValue = availableValue
        self.secondaryValue = secondaryValue
        self.inflows = inflows
        self.outflows = outflows
        self.expenseCategories = expenseCategories
        self.incomeCategories = incomeCategories
        self.purchases = purchases
    }
}

public struct BalanceHistorySeries: Sendable, Equatable {
    public let accountID: UUID?
    public let granularity: HistoryGranularity
    public let currencyCode: String
    public let isMultiCurrencyCombined: Bool
    public let currentPeriodIndex: Int
    public let points: [HistoryPeriodPoint]

    public var availableMetrics: [HistoryMetric] {
        HistoryMetric.metrics(forAccountID: accountID)
    }

    public var defaultMetric: HistoryMetric {
        accountID == nil ? .netWorth : .balance
    }

    public init(
        accountID: UUID?,
        granularity: HistoryGranularity,
        currencyCode: String,
        isMultiCurrencyCombined: Bool,
        currentPeriodIndex: Int,
        points: [HistoryPeriodPoint]
    ) {
        self.accountID = accountID
        self.granularity = granularity
        self.currencyCode = currencyCode
        self.isMultiCurrencyCombined = isMultiCurrencyCombined
        self.currentPeriodIndex = currentPeriodIndex
        self.points = points
    }
}

private struct BalanceDelta {
    let date: Date
    let accountID: UUID
    let delta: Int128
}

private struct ReserveDelta {
    let date: Date
    let id: String
    let goalID: UUID
    let accountID: UUID
    let delta: Int128
}

private struct GoalAccountKey: Hashable {
    let goalID: UUID
    let accountID: UUID
}

private struct PeriodFlowBucket {
    var inflows: Int128 = 0
    var outflows: Int128 = 0
    var expenseItems: [(parent: String, amount: Int64, purchase: Purchase)] = []
    var incomeItems: [(parent: String, amount: Int64, purchase: Purchase)] = []
    var purchaseIDs: Set<UUID> = []
    var purchases: [Purchase] = []

    mutating func appendPurchase(_ purchase: Purchase) {
        if purchaseIDs.insert(purchase.id).inserted {
            purchases.append(purchase)
        }
    }
}

public extension Ledger {
    func balanceHistory(
        accountID: UUID? = nil,
        granularity: HistoryGranularity = .month,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> BalanceHistorySeries {
        let scopedAccounts: [Account]
        let seriesCurrency: String
        let isMultiCurrencyCombined: Bool

        if let accountID {
            guard let account = accounts.first(where: { $0.id == accountID }) else {
                return BalanceHistorySeries(
                    accountID: accountID,
                    granularity: granularity,
                    currencyCode: currencyCode,
                    isMultiCurrencyCombined: false,
                    currentPeriodIndex: 0,
                    points: []
                )
            }
            scopedAccounts = [account]
            seriesCurrency = account.currencyCode
            isMultiCurrencyCombined = false
        } else {
            scopedAccounts = visibleAccounts.filter(\.includeInTotals)
            seriesCurrency = currencyCode
            isMultiCurrencyCombined = scopedAccounts.contains { $0.currencyCode != seriesCurrency }
        }

        let scopedIDs = Set(scopedAccounts.map(\.id))

        // 1. Collect per-account effectiveStart and timeline date bounds.
        var earliestRecord: Date?
        var latestAnchor = now
        func considerRecord(_ date: Date) {
            if let current = earliestRecord {
                if date < current { earliestRecord = date }
            } else {
                earliestRecord = date
            }
            if date > latestAnchor {
                latestAnchor = date
            }
        }

        var earliestActivityByAccount: [UUID: Date] = [:]
        func considerAccountActivity(_ date: Date, for id: UUID) {
            if let current = earliestActivityByAccount[id] {
                if date < current { earliestActivityByAccount[id] = date }
            } else {
                earliestActivityByAccount[id] = date
            }
            considerRecord(date)
        }

        for account in scopedAccounts {
            if let openedAt = account.openedAt {
                considerRecord(openedAt)
            }
        }

        for purchase in purchases {
            if scopedIDs.contains(purchase.accountID) {
                considerAccountActivity(purchase.date, for: purchase.accountID)
            }
            if let destID = purchase.destinationAccountID, scopedIDs.contains(destID) {
                considerAccountActivity(purchase.date, for: destID)
            }
            for payment in purchase.repayments where scopedIDs.contains(payment.accountID) {
                considerAccountActivity(payment.date, for: payment.accountID)
            }
        }

        for valuation in investmentValuations where scopedIDs.contains(valuation.accountID) {
            considerAccountActivity(valuation.date, for: valuation.accountID)
        }

        for adjustment in balanceAdjustments where scopedIDs.contains(adjustment.accountID) {
            considerAccountActivity(adjustment.date, for: adjustment.accountID)
        }

        for goal in savingsGoals {
            for event in goal.events {
                if let eventAccountID = event.accountID, scopedIDs.contains(eventAccountID) {
                    considerAccountActivity(event.date, for: eventAccountID)
                }
                for released in event.releasedAllocations where scopedIDs.contains(released.accountID) {
                    considerAccountActivity(event.date, for: released.accountID)
                }
            }
        }

        var effectiveStartByAccount: [UUID: Date] = [:]
        effectiveStartByAccount.reserveCapacity(scopedAccounts.count)
        for account in scopedAccounts {
            let opened = account.openedAt ?? .distantPast
            let earliest = earliestActivityByAccount[account.id] ?? .distantFuture
            effectiveStartByAccount[account.id] = min(opened, earliest)
        }

        // 2. Build contiguous half-open period intervals [start, end).
        let intervals = buildHistoryIntervals(
            earliestRecord: earliestRecord,
            latestAnchor: latestAnchor,
            granularity: granularity,
            calendar: calendar
        )
        guard !intervals.isEmpty else {
            return BalanceHistorySeries(
                accountID: accountID,
                granularity: granularity,
                currencyCode: seriesCurrency,
                isMultiCurrencyCombined: isMultiCurrencyCombined,
                currentPeriodIndex: 0,
                points: []
            )
        }

        let currentPeriodIndex = intervalIndex(containing: now, in: intervals) ?? (intervals.count - 1)

        // 3. Build chronological balance deltas (opening balances + purchases + repayments + investment gains).
        var balanceDeltas: [BalanceDelta] = []
        for account in scopedAccounts where account.openingBalance != 0 {
            let start = effectiveStartByAccount[account.id] ?? .distantPast
            balanceDeltas.append(BalanceDelta(date: start, accountID: account.id, delta: Int128(account.openingBalance)))
        }

        for purchase in purchases {
            switch purchase.kind {
            case .expense:
                if scopedIDs.contains(purchase.accountID) {
                    balanceDeltas.append(BalanceDelta(date: purchase.date, accountID: purchase.accountID, delta: -Int128(purchase.total)))
                }
                for payment in purchase.repayments where scopedIDs.contains(payment.accountID) {
                    let credited = payment.creditedAmount ?? payment.amount
                    balanceDeltas.append(BalanceDelta(date: payment.date, accountID: payment.accountID, delta: Int128(credited)))
                }
            case .income:
                if scopedIDs.contains(purchase.accountID) {
                    balanceDeltas.append(BalanceDelta(date: purchase.date, accountID: purchase.accountID, delta: Int128(purchase.total)))
                }
            case .transfer:
                if scopedIDs.contains(purchase.accountID) {
                    balanceDeltas.append(BalanceDelta(date: purchase.date, accountID: purchase.accountID, delta: -Int128(purchase.total)))
                }
                if let destID = purchase.destinationAccountID, scopedIDs.contains(destID) {
                    let credited = purchase.destinationTotal ?? purchase.total
                    balanceDeltas.append(BalanceDelta(date: purchase.date, accountID: destID, delta: Int128(credited)))
                }
            }
        }

        for adjustment in balanceAdjustments where scopedIDs.contains(adjustment.accountID) {
            balanceDeltas.append(BalanceDelta(
                date: adjustment.date,
                accountID: adjustment.accountID,
                delta: Int128(adjustment.deltaCents)
            ))
        }

        for account in scopedAccounts where account.kind == .investment {
            for resolved in resolvedInvestmentValuations(for: account.id) where resolved.gainCents != 0 {
                balanceDeltas.append(BalanceDelta(
                    date: resolved.valuation.date,
                    accountID: account.id,
                    delta: Int128(resolved.gainCents)
                ))
            }
        }
        for account in scopedAccounts where account.kind == .loan {
            guard let config = account.loanConfig, config.interestAccrual != .off else { continue }
            var previousTotalInterest: Int128 = 0
            for interval in intervals {
                let pointDate = min(interval.end.addingTimeInterval(-1), now)
                let totalInterest: Int128
                if let accrual = loanAccrualState(for: account.id, asOf: pointDate, calendar: calendar) {
                    totalInterest = Int128(accrual.totalCapitalizedInterestCents) + Int128(accrual.unbilledInterestCents)
                } else {
                    totalInterest = 0
                }
                let delta = totalInterest - previousTotalInterest
                if delta != 0 {
                    balanceDeltas.append(BalanceDelta(
                        date: pointDate,
                        accountID: account.id,
                        delta: -delta
                    ))
                    previousTotalInterest = totalInterest
                }
            }
        }
        balanceDeltas.sort { $0.date < $1.date }

        // 4. Build chronological reserve deltas across active and closed goals.
        var reserveDeltas: [ReserveDelta] = []
        for goal in savingsGoals {
            var eventNetByAccount: [UUID: Int128] = [:]
            for event in goal.events {
                switch event.kind {
                case .topUp:
                    if let eventAccountID = event.accountID, scopedIDs.contains(eventAccountID) {
                        let d = Int128(event.amount)
                        reserveDeltas.append(ReserveDelta(
                            date: event.date,
                            id: event.id.uuidString,
                            goalID: goal.id,
                            accountID: eventAccountID,
                            delta: d
                        ))
                        eventNetByAccount[eventAccountID, default: 0] += d
                    }
                case .withdraw:
                    if let eventAccountID = event.accountID, scopedIDs.contains(eventAccountID) {
                        let d = -Int128(event.amount)
                        reserveDeltas.append(ReserveDelta(
                            date: event.date,
                            id: event.id.uuidString,
                            goalID: goal.id,
                            accountID: eventAccountID,
                            delta: d
                        ))
                        eventNetByAccount[eventAccountID, default: 0] += d
                    }
                case .closeRelease, .closeConsolidate:
                    for released in event.releasedAllocations where scopedIDs.contains(released.accountID) {
                        let d = -Int128(released.reservedCents)
                        reserveDeltas.append(ReserveDelta(
                            date: event.date,
                            id: event.id.uuidString,
                            goalID: goal.id,
                            accountID: released.accountID,
                            delta: d
                        ))
                        eventNetByAccount[released.accountID, default: 0] += d
                    }
                }
            }

            if goal.status == .active {
                for alloc in goal.allocations where scopedIDs.contains(alloc.accountID) {
                    let diff = Int128(alloc.reservedCents) - eventNetByAccount[alloc.accountID, default: 0]
                    if diff != 0 {
                        let baselineDate = effectiveStartByAccount[alloc.accountID] ?? .distantPast
                        reserveDeltas.append(ReserveDelta(
                            date: baselineDate,
                            id: "",
                            goalID: goal.id,
                            accountID: alloc.accountID,
                            delta: diff
                        ))
                    }
                }
            }
        }
        reserveDeltas.sort { ($0.date, $0.id) < ($1.date, $1.id) }

        // 5. Bucket inflows, outflows, category breakdowns, and transactions per period.
        var flowBuckets = Array(repeating: PeriodFlowBucket(), count: intervals.count)
        let isCombined = accountID == nil

        for purchase in purchases {
            switch purchase.kind {
            case .expense:
                if scopedIDs.contains(purchase.accountID),
                   let idx = intervalIndex(containing: purchase.date, in: intervals) {
                    let amount = isCombined
                        ? convert(
                            purchase.total, from: currency(for: purchase.accountID), to: seriesCurrency, on: purchase.date,
                            purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal, calendar: calendar
                        )
                        : purchase.total
                    flowBuckets[idx].outflows += Int128(amount)
                    let parent = parentCategoryName(purchase.category)
                    flowBuckets[idx].expenseItems.append((parent, amount, purchase))
                    flowBuckets[idx].appendPurchase(purchase)
                }
                for payment in purchase.repayments where scopedIDs.contains(payment.accountID) {
                    if let idx = intervalIndex(containing: payment.date, in: intervals) {
                        let credited = payment.creditedAmount ?? payment.amount
                        let amount = isCombined
                            ? convert(credited, from: currency(for: payment.accountID), to: seriesCurrency, on: payment.date, calendar: calendar)
                            : credited
                        flowBuckets[idx].inflows += Int128(amount)
                        flowBuckets[idx].appendPurchase(purchase)
                    }
                }
            case .income:
                if scopedIDs.contains(purchase.accountID),
                   let idx = intervalIndex(containing: purchase.date, in: intervals) {
                    let amount = isCombined
                        ? convert(
                            purchase.total, from: currency(for: purchase.accountID), to: seriesCurrency, on: purchase.date,
                            purchaseTotal: purchase.total, originalCurrency: purchase.originalCurrency, originalTotal: purchase.originalTotal, calendar: calendar
                        )
                        : purchase.total
                    flowBuckets[idx].inflows += Int128(amount)
                    let parent = parentCategoryName(purchase.category)
                    flowBuckets[idx].incomeItems.append((parent, amount, purchase))
                    flowBuckets[idx].appendPurchase(purchase)
                }
            case .transfer:
                guard let idx = intervalIndex(containing: purchase.date, in: intervals) else { continue }
                let sourceInScope = scopedIDs.contains(purchase.accountID)
                let destInScope = purchase.destinationAccountID.map { scopedIDs.contains($0) } ?? false
                if isCombined {
                    if sourceInScope && destInScope {
                        // Internal transfer between visible accounts nets to 0 in combined cash flow.
                        flowBuckets[idx].appendPurchase(purchase)
                    } else if sourceInScope {
                        let amount = convert(purchase.total, from: currency(for: purchase.accountID), to: seriesCurrency, on: purchase.date, calendar: calendar)
                        flowBuckets[idx].outflows += Int128(amount)
                        flowBuckets[idx].appendPurchase(purchase)
                    } else if destInScope, let destID = purchase.destinationAccountID {
                        let credited = purchase.destinationTotal ?? purchase.total
                        let amount = convert(credited, from: currency(for: destID), to: seriesCurrency, on: purchase.date, calendar: calendar)
                        flowBuckets[idx].inflows += Int128(amount)
                        flowBuckets[idx].appendPurchase(purchase)
                    }
                } else {
                    if sourceInScope {
                        flowBuckets[idx].outflows += Int128(purchase.total)
                        flowBuckets[idx].appendPurchase(purchase)
                    }
                    if destInScope {
                        let credited = purchase.destinationTotal ?? purchase.total
                        flowBuckets[idx].inflows += Int128(credited)
                        flowBuckets[idx].appendPurchase(purchase)
                    }
                }
            }
        }

        // 6. Sweep balances and reserves forward across intervals and assemble points.
        let labels = buildPeriodLabels(intervals: intervals, granularity: granularity, calendar: calendar)

        var runningBalance: [UUID: Int128] = [:]
        var runningGoalReserve: [GoalAccountKey: Int128] = [:]
        var goalKeysByAccount: [UUID: Set<GoalAccountKey>] = [:]
        var balCursor = 0
        var resCursor = 0

        var points: [HistoryPeriodPoint] = []
        points.reserveCapacity(intervals.count)

        for (index, interval) in intervals.enumerated() {
            while balCursor < balanceDeltas.count && balanceDeltas[balCursor].date < interval.end {
                let item = balanceDeltas[balCursor]
                runningBalance[item.accountID, default: 0] += item.delta
                balCursor += 1
            }
            while resCursor < reserveDeltas.count && reserveDeltas[resCursor].date < interval.end {
                let item = reserveDeltas[resCursor]
                let key = GoalAccountKey(goalID: item.goalID, accountID: item.accountID)
                runningGoalReserve[key, default: 0] += item.delta
                goalKeysByAccount[item.accountID, default: []].insert(key)
                resCursor += 1
            }

            func reservedForAccount(_ id: UUID) -> Int64 {
                guard let keys = goalKeysByAccount[id] else { return 0 }
                var sum: Int128 = 0
                for key in keys {
                    let value = runningGoalReserve[key, default: 0]
                    if value > 0 { sum += value }
                }
                return Int64(clamping: sum)
            }

            let primaryValue: Int64
            let availableValue: Int64
            let secondaryValue: Int64

            if isCombined {
                var netSum: Int128 = 0
                var availSum: Int128 = 0
                var debtSum: Int128 = 0

                let useLiveRate = index >= currentPeriodIndex
                let periodValuationDate = min(interval.end.addingTimeInterval(-1), now)
                for account in scopedAccounts {
                    let bal = Int64(clamping: runningBalance[account.id, default: 0])
                    let res = reservedForAccount(account.id)
                    let baseBal = useLiveRate
                        ? convert(bal, from: account.currencyCode, to: seriesCurrency)
                        : convert(bal, from: account.currencyCode, to: seriesCurrency, on: periodValuationDate, calendar: calendar)
                    let baseRes = useLiveRate
                        ? convert(res, from: account.currencyCode, to: seriesCurrency)
                        : convert(res, from: account.currencyCode, to: seriesCurrency, on: periodValuationDate, calendar: calendar)
                    let baseAvail = Int64(clamping: Int128(baseBal) - Int128(baseRes))
                    let owed: Int64 = account.kind.isLiability && bal < 0 ? Int64(clamping: bal.magnitude) : 0
                    let baseOwed = useLiveRate
                        ? convert(owed, from: account.currencyCode, to: seriesCurrency)
                        : convert(owed, from: account.currencyCode, to: seriesCurrency, on: periodValuationDate, calendar: calendar)

                    netSum += Int128(baseBal)
                    if account.kind.isLiquid {
                        availSum += Int128(baseAvail)
                    }
                    debtSum += Int128(baseOwed)
                }

                primaryValue = Int64(clamping: netSum)
                availableValue = Int64(clamping: availSum)
                secondaryValue = Int64(clamping: debtSum)
            } else if let account = scopedAccounts.first {
                let bal = Int64(clamping: runningBalance[account.id, default: 0])
                let res = reservedForAccount(account.id)
                primaryValue = bal
                secondaryValue = res
                availableValue = Int64(clamping: Int128(bal) - Int128(res))
            } else {
                primaryValue = 0
                availableValue = 0
                secondaryValue = 0
            }

            let bucket = flowBuckets[index]
            let expenseCategories = buildCategoryRows(kind: .expense, items: bucket.expenseItems)
            let incomeCategories = buildCategoryRows(kind: .income, items: bucket.incomeItems)
            let sortedPurchases = bucket.purchases.sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return lhs.id.uuidString > rhs.id.uuidString
            }

            let labelPair = labels[index]
            points.append(HistoryPeriodPoint(
                id: labelPair.id,
                index: index,
                interval: interval,
                label: labelPair.short,
                fullLabel: labelPair.full,
                primaryValue: primaryValue,
                availableValue: availableValue,
                secondaryValue: secondaryValue,
                inflows: Int64(clamping: bucket.inflows),
                outflows: Int64(clamping: bucket.outflows),
                expenseCategories: expenseCategories,
                incomeCategories: incomeCategories,
                purchases: sortedPurchases
            ))
        }

        return BalanceHistorySeries(
            accountID: accountID,
            granularity: granularity,
            currencyCode: seriesCurrency,
            isMultiCurrencyCombined: isMultiCurrencyCombined,
            currentPeriodIndex: currentPeriodIndex,
            points: points
        )
    }

    // MARK: - Helpers

    private func parentCategoryName(_ category: String) -> String {
        let raw = String(category.prefix { $0 != "/" }).trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty || Purchase.isUncategorizedCategory(raw) {
            return Purchase.uncategorizedCategory
        }
        return raw
    }

    private func buildCategoryRows(
        kind: Purchase.Kind,
        items: [(parent: String, amount: Int64, purchase: Purchase)]
    ) -> [HistoryCategoryRow] {
        let positiveItems = items.filter { $0.amount > 0 }
        guard !positiveItems.isEmpty else { return [] }

        let total = positiveItems.reduce(into: Int128(0)) { $0 += Int128($1.amount) }
        guard total > 0 else { return [] }

        return Dictionary(grouping: positiveItems, by: \.parent).map { parent, group in
            let sum = group.reduce(into: Int128(0)) { $0 += Int128($1.amount) }
            let sortedPurchases = group.map(\.purchase).sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date > rhs.date }
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return HistoryCategoryRow(
                kind: kind,
                parent: parent,
                amount: Int64(clamping: sum),
                shareOfTotal: Double(sum) / Double(total),
                transactionCount: group.count,
                purchases: sortedPurchases
            )
        }
        .sorted { lhs, rhs in
            lhs.amount == rhs.amount ? lhs.parent < rhs.parent : lhs.amount > rhs.amount
        }
    }

    private func buildHistoryIntervals(
        earliestRecord: Date?,
        latestAnchor: Date,
        granularity: HistoryGranularity,
        calendar: Calendar
    ) -> [DateInterval] {
        switch granularity {
        case .week:
            guard let endWeek = calendar.dateInterval(of: .weekOfYear, for: latestAnchor) else { return [] }
            let endStart = calendar.startOfDay(for: endWeek.start)
            let minStart = calendar.date(byAdding: .day, value: -7 * (granularity.windowSize - 1), to: endStart) ?? endStart
            let capStart = calendar.date(byAdding: .day, value: -7 * (granularity.maxPeriods - 1), to: endStart) ?? minStart
            let recordStart: Date
            if let earliestRecord, let firstWeek = calendar.dateInterval(of: .weekOfYear, for: earliestRecord) {
                recordStart = calendar.startOfDay(for: firstWeek.start)
            } else {
                recordStart = minStart
            }
            let effectiveStart = max(capStart, min(minStart, recordStart))

            var result: [DateInterval] = []
            var cursor = effectiveStart
            while cursor <= endStart && result.count < granularity.maxPeriods {
                guard let next = calendar.date(byAdding: .day, value: 7, to: cursor), next > cursor else { break }
                result.append(DateInterval(start: cursor, end: next))
                cursor = next
            }
            return result

        case .month:
            let endInterval = monthInterval(containing: latestAnchor, calendar: calendar)
            let minStart = shiftedMonth(from: endInterval.start, by: -(granularity.windowSize - 1), calendar: calendar)
            let capStart = shiftedMonth(from: endInterval.start, by: -(granularity.maxPeriods - 1), calendar: calendar)
            let recordStart = earliestRecord.map { monthInterval(containing: $0, calendar: calendar).start } ?? minStart
            let effectiveStart = max(capStart, min(minStart, recordStart))

            var result: [DateInterval] = []
            var cursor = effectiveStart
            while cursor <= endInterval.start && result.count < granularity.maxPeriods {
                let interval = monthInterval(containing: cursor, calendar: calendar)
                result.append(interval)
                let next = shiftedMonth(from: interval.start, by: 1, calendar: calendar)
                guard next > cursor else { break }
                cursor = next
            }
            return result

        case .year:
            let endYear = calendar.component(.year, from: latestAnchor)
            let minStartYear = endYear - (granularity.windowSize - 1)
            let capStartYear = endYear - (granularity.maxPeriods - 1)
            let recordYear = earliestRecord.map { calendar.component(.year, from: $0) } ?? minStartYear
            let startYear = max(capStartYear, min(minStartYear, recordYear))

            var result: [DateInterval] = []
            result.reserveCapacity(endYear - startYear + 1)
            for year in startYear...endYear {
                guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                      let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else {
                    continue
                }
                result.append(DateInterval(start: start, end: end))
            }
            return result
        }
    }

    private func intervalIndex(containing date: Date, in intervals: [DateInterval]) -> Int? {
        guard let first = intervals.first, let last = intervals.last,
              date >= first.start, date < last.end else {
            return nil
        }
        var low = 0
        var high = intervals.count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            let interval = intervals[mid]
            if date < interval.start {
                high = mid - 1
            } else if date >= interval.end {
                low = mid + 1
            } else {
                return mid
            }
        }
        return nil
    }

    private func buildPeriodLabels(
        intervals: [DateInterval],
        granularity: HistoryGranularity,
        calendar: Calendar
    ) -> [(id: String, short: String, full: String)] {
        let locale = calendar.locale ?? .current

        let idFormatter = DateFormatter()
        idFormatter.locale = Locale(identifier: "en_US_POSIX")
        idFormatter.calendar = calendar
        idFormatter.timeZone = calendar.timeZone
        idFormatter.dateFormat = "yyyy-MM-dd"

        let shortMonthFormatter = DateFormatter()
        shortMonthFormatter.locale = locale
        shortMonthFormatter.calendar = calendar
        shortMonthFormatter.timeZone = calendar.timeZone
        shortMonthFormatter.dateFormat = "MMM"

        let shortMonthYearFormatter = DateFormatter()
        shortMonthYearFormatter.locale = locale
        shortMonthYearFormatter.calendar = calendar
        shortMonthYearFormatter.timeZone = calendar.timeZone
        shortMonthYearFormatter.dateFormat = "MMM ''yy"

        let shortDayMonthFormatter = DateFormatter()
        shortDayMonthFormatter.locale = locale
        shortDayMonthFormatter.calendar = calendar
        shortDayMonthFormatter.timeZone = calendar.timeZone
        shortDayMonthFormatter.dateFormat = "d MMM"

        let shortDayMonthYearFormatter = DateFormatter()
        shortDayMonthYearFormatter.locale = locale
        shortDayMonthYearFormatter.calendar = calendar
        shortDayMonthYearFormatter.timeZone = calendar.timeZone
        shortDayMonthYearFormatter.dateFormat = "d MMM ''yy"

        let fullDayMonthYearFormatter = DateFormatter()
        fullDayMonthYearFormatter.locale = locale
        fullDayMonthYearFormatter.calendar = calendar
        fullDayMonthYearFormatter.timeZone = calendar.timeZone
        fullDayMonthYearFormatter.dateFormat = "d MMM yyyy"

        let years = intervals.map { calendar.component(.year, from: $0.start) }
        let spansMultipleYears = Set(years).count > 1

        return intervals.enumerated().map { index, interval in
            let year = years[index]
            let showYear = spansMultipleYears && (
                index == 0
                    || years[index] != years[index - 1]
                    || (index + 1 < years.count && years[index] != years[index + 1])
            )
            let idPrefix = granularity.shortLabel
            let id = "\(idPrefix)-\(idFormatter.string(from: interval.start))"

            switch granularity {
            case .month:
                let short = showYear
                    ? shortMonthYearFormatter.string(from: interval.start)
                    : shortMonthFormatter.string(from: interval.start)
                let full = monthLabel(containing: interval.start, calendar: calendar)
                return (id, short, full)

            case .week:
                let short = showYear
                    ? shortDayMonthYearFormatter.string(from: interval.start)
                    : shortDayMonthFormatter.string(from: interval.start)
                let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.start
                let sameYear = calendar.isDate(interval.start, equalTo: lastDay, toGranularity: .year)
                let firstPart = sameYear
                    ? shortDayMonthFormatter.string(from: interval.start)
                    : fullDayMonthYearFormatter.string(from: interval.start)
                let full = "\(firstPart) – \(fullDayMonthYearFormatter.string(from: lastDay))"
                return (id, short, full)

            case .year:
                let label = String(year)
                return ("Y-\(label)", label, label)
            }
        }
    }
}
