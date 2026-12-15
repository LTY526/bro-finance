import Domain
import Foundation

public enum InvestmentValuationTimestamp {
    /// Returns `now` when `pickedDay` is on the same calendar day as `now`;
    /// otherwise returns `23:59:59` on `pickedDay` in `calendar` so same-day transfers
    /// logged at any time of day count in `balanceBefore`.
    public static func resolve(pickedDay: Date, now: Date = .now, calendar: Calendar = .current) -> Date {
        if calendar.isDate(pickedDay, inSameDayAs: now) {
            return now
        }
        var components = calendar.dateComponents([.year, .month, .day], from: pickedDay)
        components.hour = 23
        components.minute = 59
        components.second = 59
        return calendar.date(from: components) ?? pickedDay
    }
}

public struct ResolvedInvestmentValuation: Identifiable, Sendable, Equatable {
    public let valuation: InvestmentValuation
    public let balanceBeforeCents: Int64
    public let gainCents: Int64
    public let returnRate: Double?

    public var id: UUID { valuation.id }

    public init(
        valuation: InvestmentValuation,
        balanceBeforeCents: Int64,
        gainCents: Int64,
        returnRate: Double?
    ) {
        self.valuation = valuation
        self.balanceBeforeCents = balanceBeforeCents
        self.gainCents = gainCents
        self.returnRate = returnRate
    }
}

public struct InvestmentReturnPeriod: Identifiable, Sendable, Equatable {
    public let id: String
    public let periodStart: Date
    public let label: String
    public let fullLabel: String
    public let gainCents: Int64
    public let updateCount: Int
    public let latestValueCents: Int64?

    public var hasUpdates: Bool { updateCount > 0 }

    public init(
        id: String,
        periodStart: Date,
        label: String,
        fullLabel: String,
        gainCents: Int64,
        updateCount: Int,
        latestValueCents: Int64? = nil
    ) {
        self.id = id
        self.periodStart = periodStart
        self.label = label
        self.fullLabel = fullLabel
        self.gainCents = gainCents
        self.updateCount = updateCount
        self.latestValueCents = latestValueCents
    }
}

public struct InvestmentAccountSummary: Sendable, Equatable {
    public let accountID: UUID
    public let currencyCode: String
    public let currentValueCents: Int64
    public let totalGainCents: Int64
    public let totalCapitalInCents: Int64
    public let totalReturnRate: Double?
    public let averageMonthlyGainCents: Int64?
    public let latestValuation: ResolvedInvestmentValuation?
    public let valuations: [ResolvedInvestmentValuation]
    public let monthlyPeriods: [InvestmentReturnPeriod]
    public let yearlyPeriods: [InvestmentReturnPeriod]

    public var valuationsNewestFirst: [ResolvedInvestmentValuation] {
        valuations.reversed()
    }

    public init(
        accountID: UUID,
        currencyCode: String,
        currentValueCents: Int64,
        totalGainCents: Int64,
        totalCapitalInCents: Int64,
        totalReturnRate: Double?,
        averageMonthlyGainCents: Int64?,
        latestValuation: ResolvedInvestmentValuation?,
        valuations: [ResolvedInvestmentValuation],
        monthlyPeriods: [InvestmentReturnPeriod],
        yearlyPeriods: [InvestmentReturnPeriod]
    ) {
        self.accountID = accountID
        self.currencyCode = currencyCode
        self.currentValueCents = currentValueCents
        self.totalGainCents = totalGainCents
        self.totalCapitalInCents = totalCapitalInCents
        self.totalReturnRate = totalReturnRate
        self.averageMonthlyGainCents = averageMonthlyGainCents
        self.latestValuation = latestValuation
        self.valuations = valuations
        self.monthlyPeriods = monthlyPeriods
        self.yearlyPeriods = yearlyPeriods
    }
}

public struct InvestmentsPortfolioSummary: Sendable, Equatable {
    public let baseCurrencyCode: String
    public let accountCount: Int
    public let totalValueBaseCents: Int64
    public let totalGainBaseCents: Int64
    public let totalCapitalInBaseCents: Int64
    public let totalReturnRate: Double?
    public let lastUpdated: Date?
    public let accountSummaries: [UUID: InvestmentAccountSummary]

    public init(
        baseCurrencyCode: String,
        accountCount: Int,
        totalValueBaseCents: Int64,
        totalGainBaseCents: Int64,
        totalCapitalInBaseCents: Int64,
        totalReturnRate: Double?,
        lastUpdated: Date?,
        accountSummaries: [UUID: InvestmentAccountSummary]
    ) {
        self.baseCurrencyCode = baseCurrencyCode
        self.accountCount = accountCount
        self.totalValueBaseCents = totalValueBaseCents
        self.totalGainBaseCents = totalGainBaseCents
        self.totalCapitalInBaseCents = totalCapitalInBaseCents
        self.totalReturnRate = totalReturnRate
        self.lastUpdated = lastUpdated
        self.accountSummaries = accountSummaries
    }
}

private struct InvestmentCashFlow {
    let date: Date
    let delta: Int128
}

public extension Ledger {
    func resolvedInvestmentValuations(for accountID: UUID) -> [ResolvedInvestmentValuation] {
        guard let account = accounts.first(where: { $0.id == accountID }),
              account.kind == .investment else {
            return []
        }

        let sortedValuations = investmentValuations
            .filter { $0.accountID == accountID }
            .sorted { ($0.date, $0.createdAt, $0.id.uuidString) < ($1.date, $1.createdAt, $1.id.uuidString) }

        guard !sortedValuations.isEmpty else { return [] }

        let flows = investmentCashFlows(for: accountID)
        var running = Int128(account.openingBalance)
        var flowIndex = 0
        var resolved: [ResolvedInvestmentValuation] = []
        resolved.reserveCapacity(sortedValuations.count)

        for valuation in sortedValuations {
            while flowIndex < flows.count && flows[flowIndex].date <= valuation.date {
                running += flows[flowIndex].delta
                flowIndex += 1
            }
            let balanceBefore = running
            let target = Int128(valuation.valueCents)
            let gain = target - balanceBefore
            let returnRate: Double? = balanceBefore > 0 ? Double(gain) / Double(balanceBefore) : nil
            resolved.append(ResolvedInvestmentValuation(
                valuation: valuation,
                balanceBeforeCents: Int64(clamping: balanceBefore),
                gainCents: Int64(clamping: gain),
                returnRate: returnRate
            ))
            running = target
        }

        return resolved
    }

    func investmentBalanceBefore(
        accountID: UUID,
        on date: Date,
        excludingValuationID: UUID? = nil
    ) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }),
              account.kind == .investment else {
            return 0
        }

        let flows = investmentCashFlows(for: accountID)
        let existingTarget = excludingValuationID.flatMap { targetID in
            investmentValuations.first(where: { $0.id == targetID && $0.accountID == accountID })
        }

        let priorValuations = investmentValuations
            .filter { valuation in
                guard valuation.accountID == accountID, valuation.id != excludingValuationID else {
                    return false
                }
                if valuation.date < date { return true }
                if valuation.date > date { return false }
                guard let existingTarget else { return true }
                return (valuation.createdAt, valuation.id.uuidString) < (existingTarget.createdAt, existingTarget.id.uuidString)
            }
            .sorted { ($0.date, $0.createdAt, $0.id.uuidString) < ($1.date, $1.createdAt, $1.id.uuidString) }

        var running = Int128(account.openingBalance)
        var flowIndex = 0
        for valuation in priorValuations {
            while flowIndex < flows.count && flows[flowIndex].date <= valuation.date {
                running += flows[flowIndex].delta
                flowIndex += 1
            }
            running = Int128(valuation.valueCents)
        }
        while flowIndex < flows.count && flows[flowIndex].date <= date {
            running += flows[flowIndex].delta
            flowIndex += 1
        }
        return Int64(clamping: running)
    }

    func investmentSummary(
        for accountID: UUID,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> InvestmentAccountSummary {
        guard let account = accounts.first(where: { $0.id == accountID }),
              account.kind == .investment else {
            return InvestmentAccountSummary(
                accountID: accountID,
                currencyCode: currency(for: accountID),
                currentValueCents: 0,
                totalGainCents: 0,
                totalCapitalInCents: 0,
                totalReturnRate: nil,
                averageMonthlyGainCents: nil,
                latestValuation: nil,
                valuations: [],
                monthlyPeriods: Self.buildMonthlyPeriods(resolved: [], asOf: now, calendar: calendar),
                yearlyPeriods: Self.buildYearlyPeriods(resolved: [], asOf: now, calendar: calendar)
            )
        }

        let resolved = resolvedInvestmentValuations(for: accountID)
        let flows = investmentCashFlows(for: accountID)
        let positiveFlows = flows.reduce(Int128(0)) { $0 + ($1.delta > 0 ? $1.delta : 0) }
        let capitalIn128 = max(Int128(0), Int128(account.openingBalance)) + positiveFlows
        let totalGain128 = resolved.reduce(Int128(0)) { $0 + Int128($1.gainCents) }
        let totalReturnRate: Double? = capitalIn128 > 0 ? Double(totalGain128) / Double(capitalIn128) : nil

        let averageMonthlyGainCents: Int64?
        if let firstValuation = resolved.first, let lastValuation = resolved.last {
            let startMonth = Self.startOfCalendarMonth(containing: firstValuation.valuation.date, calendar: calendar)
            let endDate = max(now, lastValuation.valuation.date)
            let endMonth = Self.startOfCalendarMonth(containing: endDate, calendar: calendar)
            let diff = calendar.dateComponents([.month], from: startMonth, to: endMonth).month ?? 0
            let elapsedMonths = max(1, diff + 1)
            averageMonthlyGainCents = Self.roundedDivide(totalGain128, by: Int128(elapsedMonths))
        } else {
            averageMonthlyGainCents = nil
        }

        let monthlyPeriods = Self.buildMonthlyPeriods(resolved: resolved, asOf: now, calendar: calendar)
        let yearlyPeriods = Self.buildYearlyPeriods(resolved: resolved, asOf: now, calendar: calendar)

        return InvestmentAccountSummary(
            accountID: accountID,
            currencyCode: account.currencyCode,
            currentValueCents: balance(for: accountID),
            totalGainCents: Int64(clamping: totalGain128),
            totalCapitalInCents: Int64(clamping: capitalIn128),
            totalReturnRate: totalReturnRate,
            averageMonthlyGainCents: averageMonthlyGainCents,
            latestValuation: resolved.last,
            valuations: resolved,
            monthlyPeriods: monthlyPeriods,
            yearlyPeriods: yearlyPeriods
        )
    }

    func investmentsPortfolioSummary(
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> InvestmentsPortfolioSummary {
        let investmentAccounts = activeAccounts.filter { $0.kind == .investment }
        var totalValueBase: Int128 = 0
        var totalGainBase: Int128 = 0
        var totalCapitalInBase: Int128 = 0
        var lastUpdated: Date?
        var summaries: [UUID: InvestmentAccountSummary] = [:]
        summaries.reserveCapacity(investmentAccounts.count)

        for account in investmentAccounts {
            let summary = investmentSummary(for: account.id, asOf: now, calendar: calendar)
            summaries[account.id] = summary
            totalValueBase += Int128(convert(summary.currentValueCents, from: account.currencyCode, to: currencyCode))
            totalGainBase += Int128(convert(summary.totalGainCents, from: account.currencyCode, to: currencyCode))
            totalCapitalInBase += Int128(convert(summary.totalCapitalInCents, from: account.currencyCode, to: currencyCode))
            if let updated = summary.latestValuation?.valuation.date {
                if let current = lastUpdated {
                    if updated > current { lastUpdated = updated }
                } else {
                    lastUpdated = updated
                }
            }
        }

        let totalReturnRate: Double? = totalCapitalInBase > 0
            ? Double(totalGainBase) / Double(totalCapitalInBase)
            : nil

        return InvestmentsPortfolioSummary(
            baseCurrencyCode: currencyCode,
            accountCount: investmentAccounts.count,
            totalValueBaseCents: Int64(clamping: totalValueBase),
            totalGainBaseCents: Int64(clamping: totalGainBase),
            totalCapitalInBaseCents: Int64(clamping: totalCapitalInBase),
            totalReturnRate: totalReturnRate,
            lastUpdated: lastUpdated,
            accountSummaries: summaries
        )
    }

    // MARK: - Helpers

    private func investmentCashFlows(for accountID: UUID) -> [InvestmentCashFlow] {
        var flows: [InvestmentCashFlow] = []
        for purchase in purchases {
            switch purchase.kind {
            case .expense:
                if purchase.accountID == accountID {
                    flows.append(InvestmentCashFlow(date: purchase.date, delta: -Int128(purchase.total)))
                }
                for payment in purchase.repayments where payment.accountID == accountID {
                    flows.append(InvestmentCashFlow(
                        date: payment.date,
                        delta: Int128(payment.creditedAmount ?? payment.amount)
                    ))
                }
            case .income:
                if purchase.accountID == accountID {
                    flows.append(InvestmentCashFlow(date: purchase.date, delta: Int128(purchase.total)))
                }
            case .transfer:
                if purchase.accountID == accountID {
                    flows.append(InvestmentCashFlow(date: purchase.date, delta: -Int128(purchase.total)))
                }
                if purchase.destinationAccountID == accountID {
                    flows.append(InvestmentCashFlow(
                        date: purchase.date,
                        delta: Int128(purchase.destinationTotal ?? purchase.total)
                    ))
                }
            }
        }
        return flows.sorted { $0.date < $1.date }
    }

    private static func startOfCalendarMonth(containing date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps) ?? date
    }

    private static func roundedDivide(_ numerator: Int128, by denominator: Int128) -> Int64 {
        guard denominator > 0 else { return 0 }
        let quotient = numerator / denominator
        let remainder = numerator % denominator
        let rounded: Int128
        if remainder != 0 && (remainder.magnitude * 2) >= denominator.magnitude {
            rounded = quotient + (numerator >= 0 ? 1 : -1)
        } else {
            rounded = quotient
        }
        return Int64(clamping: rounded)
    }

    private static func buildMonthlyPeriods(
        resolved: [ResolvedInvestmentValuation],
        asOf now: Date,
        calendar: Calendar,
        count: Int = 12
    ) -> [InvestmentReturnPeriod] {
        let endDate = max(now, resolved.last?.valuation.date ?? now)
        let endMonth = startOfCalendarMonth(containing: endDate, calendar: calendar)

        var buckets: [String: (gain: Int128, count: Int, latestValue: Int64)] = [:]
        for item in resolved {
            let comps = calendar.dateComponents([.year, .month], from: item.valuation.date)
            guard let year = comps.year, let month = comps.month else { continue }
            let key = String(format: "%04d-%02d", year, month)
            var bucket = buckets[key] ?? (0, 0, item.valuation.valueCents)
            bucket.gain += Int128(item.gainCents)
            bucket.count += 1
            bucket.latestValue = item.valuation.valueCents
            buckets[key] = bucket
        }

        let monthCount = max(1, count)
        return (0..<monthCount).reversed().compactMap { offset in
            guard let monthStart = calendar.date(byAdding: .month, value: -offset, to: endMonth) else {
                return nil
            }
            let comps = calendar.dateComponents([.year, .month], from: monthStart)
            guard let year = comps.year, let month = comps.month else { return nil }
            let key = String(format: "%04d-%02d", year, month)
            let bucket = buckets[key]
            return InvestmentReturnPeriod(
                id: key,
                periodStart: monthStart,
                label: monthShortLabel(monthStart, calendar: calendar),
                fullLabel: monthFullLabel(monthStart, calendar: calendar),
                gainCents: Int64(clamping: bucket?.gain ?? 0),
                updateCount: bucket?.count ?? 0,
                latestValueCents: bucket?.latestValue
            )
        }
    }

    private static func buildYearlyPeriods(
        resolved: [ResolvedInvestmentValuation],
        asOf now: Date,
        calendar: Calendar,
        minimumYears: Int = 5
    ) -> [InvestmentReturnPeriod] {
        let endDate = max(now, resolved.last?.valuation.date ?? now)
        let endYear = calendar.component(.year, from: endDate)
        let firstYear = resolved.first.map { calendar.component(.year, from: $0.valuation.date) } ?? endYear
        let startYear = max(endYear - 19, min(firstYear, endYear - max(1, minimumYears) + 1))

        var buckets: [Int: (gain: Int128, count: Int, latestValue: Int64)] = [:]
        for item in resolved {
            let year = calendar.component(.year, from: item.valuation.date)
            var bucket = buckets[year] ?? (0, 0, item.valuation.valueCents)
            bucket.gain += Int128(item.gainCents)
            bucket.count += 1
            bucket.latestValue = item.valuation.valueCents
            buckets[year] = bucket
        }

        return (startYear...endYear).compactMap { year in
            guard let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) else {
                return nil
            }
            let bucket = buckets[year]
            let yearLabel = String(year)
            return InvestmentReturnPeriod(
                id: yearLabel,
                periodStart: yearStart,
                label: yearLabel,
                fullLabel: yearLabel,
                gainCents: Int64(clamping: bucket?.gain ?? 0),
                updateCount: bucket?.count ?? 0,
                latestValueCents: bucket?.latestValue
            )
        }
    }

    private static func monthShortLabel(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated)
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        return date.formatted(style)
    }

    private static func monthFullLabel(_ date: Date, calendar: Calendar) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).year()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        style.locale = calendar.locale ?? .current
        return date.formatted(style)
    }
}
