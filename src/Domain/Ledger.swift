import Foundation

let moneyLimit: Int64 = 1_000_000_000_000

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public struct Ledger: Codable, Sendable, Equatable {
    public static let maxMoneyCents: Int64 = moneyLimit
    private static let chargeLimitAllowingForOpeningBalance = Int128(Int64.max - moneyLimit)
    public static let supportedCurrencies = [
        "MYR", "USD", "SGD", "AUD", "CAD", "EUR", "GBP", "HKD", "THB", "INR", "CNY", "NZD", "PHP", "JPY", "IDR"
    ]
    private static let defaultUnitsPerUSD: [String: Double] = [
        "USD": 1.0,
        "MYR": 4.45,
        "SGD": 1.34,
        "AUD": 1.54,
        "CAD": 1.40,
        "EUR": 0.92,
        "GBP": 0.79,
        "HKD": 7.78,
        "THB": 34.5,
        "INR": 84.5,
        "CNY": 7.25,
        "NZD": 1.68,
        "PHP": 58.0,
        "JPY": 154.0,
        "IDR": 15_900.0
    ]

    public private(set) var currencyCode: String
    public private(set) var accounts: [Account]
    public private(set) var purchases: [Purchase]
    public private(set) var schedules: [RecurringSchedule]
    public private(set) var exchangeRates: [String: Double]
    public private(set) var exchangeRateHistory: [ExchangeRateSnapshot]
    public private(set) var historicalFXMode: HistoricalFXMode
    public private(set) var pinnedExchangeRateCurrencies: Set<String>
    public private(set) var categories: [CategoryGroupDefinition]
    public private(set) var monthStartDay: Int
    public private(set) var budgets: [Budget]
    public private(set) var savingsGoals: [SavingsGoal]
    public private(set) var investmentValuations: [InvestmentValuation]
    public private(set) var balanceAdjustments: [BalanceAdjustment]
    public private(set) var defaultShortcutAccountID: UUID?
    public private(set) var accountGroupOrder: [AccountKind]
    private var retiredIDs: Set<UUID> = []

    private enum CodingKeys: String, CodingKey {
        case currencyCode, accounts, purchases, schedules, exchangeRates, exchangeRateHistory, historicalFXMode, pinnedExchangeRateCurrencies, categories, monthStartDay, budgets, savingsGoals, investmentValuations, balanceAdjustments, defaultShortcutAccountID, accountGroupOrder, retiredIDs
    }

    public static func normalizedGroupOrder(_ order: [AccountKind]) -> [AccountKind] {
        var seen = Set<AccountKind>()
        var result: [AccountKind] = []
        for kind in order where seen.insert(kind).inserted {
            result.append(kind)
        }
        for kind in AccountKind.defaultGroupOrder where seen.insert(kind).inserted {
            result.append(kind)
        }
        return result
    }

    public init(
        accounts: [Account] = [],
        purchases: [Purchase] = [],
        schedules: [RecurringSchedule] = [],
        currencyCode: String = "USD",
        exchangeRates: [String: Double] = [:],
        exchangeRateHistory: [ExchangeRateSnapshot] = [],
        historicalFXMode: HistoricalFXMode = .transactionDate,
        pinnedExchangeRateCurrencies: Set<String> = [],
        categories: [CategoryGroupDefinition] = CategoryGroupDefinition.defaultGroups,
        monthStartDay: Int = 1,
        budgets: [Budget] = [],
        savingsGoals: [SavingsGoal] = [],
        investmentValuations: [InvestmentValuation] = [],
        balanceAdjustments: [BalanceAdjustment] = [],
        defaultShortcutAccountID: UUID? = nil,
        accountGroupOrder: [AccountKind] = AccountKind.defaultGroupOrder
    ) {
        self.currencyCode = currencyCode
        self.accounts = accounts
        self.purchases = purchases
        self.schedules = schedules
        self.exchangeRates = exchangeRates
        self.exchangeRateHistory = ExchangeRateSnapshot.normalize(exchangeRateHistory, supportedCurrencies: Self.supportedCurrencies)
        self.historicalFXMode = historicalFXMode
        self.pinnedExchangeRateCurrencies = pinnedExchangeRateCurrencies.filter {
            Self.supportedCurrencies.contains($0) && $0 != currencyCode
        }
        self.categories = categories
        self.monthStartDay = monthStartDay
        self.budgets = budgets
        self.savingsGoals = savingsGoals
        self.investmentValuations = investmentValuations
        self.balanceAdjustments = balanceAdjustments
        self.defaultShortcutAccountID = defaultShortcutAccountID
        self.accountGroupOrder = Self.normalizedGroupOrder(accountGroupOrder)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let baseCurrencyCode = try container.decode(String.self, forKey: .currencyCode)
        currencyCode = baseCurrencyCode
        accounts = try container.decode([Account].self, forKey: .accounts)
        purchases = try container.decode([Purchase].self, forKey: .purchases)
        schedules = try container.decode([RecurringSchedule].self, forKey: .schedules)
        exchangeRates = try container.decode([String: Double].self, forKey: .exchangeRates)
        let rawHistory = try container.decodeIfPresent([ExchangeRateSnapshot].self, forKey: .exchangeRateHistory) ?? []
        exchangeRateHistory = ExchangeRateSnapshot.normalize(rawHistory, supportedCurrencies: Self.supportedCurrencies)
        historicalFXMode = try container.decodeIfPresent(HistoricalFXMode.self, forKey: .historicalFXMode) ?? .transactionDate
        let rawPinned = try container.decodeIfPresent(Set<String>.self, forKey: .pinnedExchangeRateCurrencies) ?? []
        pinnedExchangeRateCurrencies = rawPinned.filter {
            Self.supportedCurrencies.contains($0) && $0 != baseCurrencyCode
        }
        categories = try container.decode([CategoryGroupDefinition].self, forKey: .categories)
        monthStartDay = try container.decode(Int.self, forKey: .monthStartDay)
        budgets = try container.decode([Budget].self, forKey: .budgets)
        savingsGoals = try container.decodeIfPresent([SavingsGoal].self, forKey: .savingsGoals) ?? []
        investmentValuations = try container.decodeIfPresent([InvestmentValuation].self, forKey: .investmentValuations) ?? []
        balanceAdjustments = try container.decodeIfPresent([BalanceAdjustment].self, forKey: .balanceAdjustments) ?? []
        defaultShortcutAccountID = try container.decodeIfPresent(UUID.self, forKey: .defaultShortcutAccountID)
        let rawOrder = try container.decodeIfPresent([AccountKind].self, forKey: .accountGroupOrder) ?? AccountKind.defaultGroupOrder
        accountGroupOrder = Self.normalizedGroupOrder(rawOrder)
        retiredIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .retiredIDs) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(currencyCode, forKey: .currencyCode)
        try container.encode(accounts, forKey: .accounts)
        try container.encode(purchases, forKey: .purchases)
        try container.encode(schedules, forKey: .schedules)
        try container.encode(exchangeRates, forKey: .exchangeRates)
        try container.encode(exchangeRateHistory, forKey: .exchangeRateHistory)
        try container.encode(historicalFXMode, forKey: .historicalFXMode)
        // Sort sets deterministically so content-hash deduplication is stable across launches.
        try container.encode(pinnedExchangeRateCurrencies.sorted(), forKey: .pinnedExchangeRateCurrencies)
        try container.encode(categories, forKey: .categories)
        try container.encode(monthStartDay, forKey: .monthStartDay)
        try container.encode(budgets, forKey: .budgets)
        try container.encode(savingsGoals, forKey: .savingsGoals)
        try container.encode(investmentValuations, forKey: .investmentValuations)
        try container.encode(balanceAdjustments, forKey: .balanceAdjustments)
        try container.encodeIfPresent(defaultShortcutAccountID, forKey: .defaultShortcutAccountID)
        try container.encode(accountGroupOrder, forKey: .accountGroupOrder)
        try container.encode(retiredIDs.sorted { $0.uuidString < $1.uuidString }, forKey: .retiredIDs)
    }

    public var canChangeCurrency: Bool { true }
    public var activeAccounts: [Account] { accounts.filter { !$0.isDeleted && !$0.isArchived } }
    public var shortcutVisibleAccounts: [Account] { activeAccounts.filter(\.displayAtShortcut) }
    public var visibleAccounts: [Account] { accounts.filter { !$0.isDeleted } }
    public var archivedAccounts: [Account] { accounts.filter { !$0.isDeleted && $0.isArchived } }

    public func canonicalCategory(for raw: String?, kind: Purchase.Kind = .expense) -> String {
        guard let stripped = raw?.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/")).trimmed,
              !stripped.isEmpty else {
            return Purchase.uncategorizedCategory
        }
        if Purchase.isUncategorizedCategory(stripped) {
            return Purchase.uncategorizedCategory
        }
        let kindGroups = categories.filter { $0.kind == kind }
        for group in kindGroups {
            for path in group.paths where path.caseInsensitiveCompare(stripped) == .orderedSame {
                return path
            }
        }
        for group in kindGroups {
            for sub in group.subcategories where sub.caseInsensitiveCompare(stripped) == .orderedSame {
                return group.name + "/" + sub
            }
        }
        let parts = stripped.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        if parts.count == 2 {
            let parent = String(parts[0]).trimmed
            let sub = String(parts[1]).trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "/")).trimmed
            if parent.isEmpty {
                return sub.isEmpty ? Purchase.uncategorizedCategory : canonicalCategory(for: sub, kind: kind)
            }
            if Purchase.isUncategorizedCategory(parent) {
                return Purchase.uncategorizedCategory
            }
            for group in kindGroups where group.name.caseInsensitiveCompare(parent) == .orderedSame {
                if sub.isEmpty { return group.name }
                if let match = group.subcategories.first(where: { $0.caseInsensitiveCompare(sub) == .orderedSame }) {
                    return group.name + "/" + match
                }
                return group.name + "/" + sub
            }
            return sub.isEmpty ? parent : parent + "/" + sub
        }
        return stripped
    }

    public func canArchiveAccount(id: UUID) -> Bool {
        let active = activeAccounts
        return active.count > 1 && active.contains { $0.id == id } && reservedAmount(for: id) == 0
    }

    public func canDeleteAccount(id: UUID) -> Bool {
        guard let account = accounts.first(where: { $0.id == id && !$0.isDeleted }) else { return false }
        return (account.isArchived || activeAccounts.count > 1) && reservedAmount(for: id) == 0
    }

    /// Opening balance plus every purchase, repayment, income and transfer on or before `date` affecting `accountID`.
    public func cashFlowBalance(for accountID: UUID, through date: Date) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        var balance = Int128(account.openingBalance)
        for flow in cashFlows(for: accountID) where flow.date <= date {
            balance += Int128(flow.deltaCents)
        }
        return Int64(clamping: balance)
    }

    /// Dated signed cash flows (ledger sign convention) that touch `accountID`.
    public func cashFlows(for accountID: UUID) -> [(date: Date, deltaCents: Int64)] {
        var flows: [(date: Date, deltaCents: Int64)] = []
        for purchase in purchases {
            switch purchase.kind {
            case .expense:
                if purchase.accountID == accountID {
                    flows.append((purchase.date, -purchase.total))
                }
                for payment in purchase.repayments where payment.accountID == accountID {
                    flows.append((payment.date, payment.creditedAmount ?? payment.amount))
                }
            case .income:
                if purchase.accountID == accountID {
                    flows.append((purchase.date, purchase.total))
                }
            case .transfer:
                if purchase.accountID == accountID {
                    flows.append((purchase.date, -purchase.total))
                }
                if purchase.destinationAccountID == accountID {
                    flows.append((purchase.date, purchase.destinationTotal ?? purchase.total))
                }
            }
        }
        for adjustment in balanceAdjustments where adjustment.accountID == accountID {
            flows.append((adjustment.date, adjustment.deltaCents))
        }
        return flows
    }

    public func cashFlowBalance(for accountID: UUID) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        var balance = Int128(account.openingBalance)
        for purchase in purchases {
            switch purchase.kind {
            case .expense:
                if purchase.accountID == accountID { balance -= Int128(purchase.total) }
                for payment in purchase.repayments where payment.accountID == accountID {
                    balance += Int128(payment.creditedAmount ?? payment.amount)
                }
            case .income:
                if purchase.accountID == accountID { balance += Int128(purchase.total) }
            case .transfer:
                if purchase.accountID == accountID { balance -= Int128(purchase.total) }
                if purchase.destinationAccountID == accountID {
                    balance += Int128(purchase.destinationTotal ?? purchase.total)
                }
            }
        }
        for adjustment in balanceAdjustments where adjustment.accountID == accountID {
            balance += Int128(adjustment.deltaCents)
        }
        return Int64(clamping: balance)
    }

    public static func defaultRate(from source: String, to target: String) -> Double {
        guard source != target else { return 1.0 }
        guard let sourcePerUSD = defaultUnitsPerUSD[source],
              let targetPerUSD = defaultUnitsPerUSD[target],
              sourcePerUSD > 0, targetPerUSD > 0 else {
            return 1.0
        }
        return targetPerUSD / sourcePerUSD
    }

    public func currency(for account: Account) -> String {
        account.currencyCode
    }

    public func currency(for accountID: UUID) -> String {
        accounts.first(where: { $0.id == accountID })?.currencyCode ?? currencyCode
    }

    public func hasInvestmentValuations(for accountID: UUID) -> Bool {
        investmentValuations.contains { $0.accountID == accountID }
    }

    public func hasBalanceAdjustments(for accountID: UUID) -> Bool {
        balanceAdjustments.contains { $0.accountID == accountID }
    }

    public func hasActivity(for accountID: UUID) -> Bool {
        if hasInvestmentValuations(for: accountID) { return true }
        if hasBalanceAdjustments(for: accountID) { return true }
        if schedules.contains(where: { $0.accountID == accountID || $0.destinationAccountID == accountID }) { return true }
        if savingsGoals.contains(where: { goal in
            goal.allocations.contains { $0.accountID == accountID }
                || goal.events.contains { event in
                    event.accountID == accountID
                        || event.releasedAllocations.contains { $0.accountID == accountID }
                }
        }) { return true }
        return purchases.contains { purchase in
            purchase.accountID == accountID
                || purchase.destinationAccountID == accountID
                || purchase.repayments.contains { $0.accountID == accountID }
        }
    }

    private func rateToBase(from currency: String) -> Double {
        guard currency != currencyCode else { return 1.0 }
        if let custom = exchangeRates[currency], custom.isFinite, custom > 0 {
            return custom
        }
        return Self.defaultRate(from: currency, to: currencyCode)
    }

    public func rate(from source: String, to target: String) -> Double {
        guard source != target else { return 1.0 }
        if target == currencyCode { return rateToBase(from: source) }
        if source == currencyCode { return 1.0 / rateToBase(from: target) }
        return rateToBase(from: source) / rateToBase(from: target)
    }

    public static func localDayKey(for date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 1970, parts.month ?? 1, parts.day ?? 1)
    }

    public func currentUnitsPerUSDTable() -> [String: Double] {
        var table: [String: Double] = ["USD": 1.0]
        for code in Self.supportedCurrencies where code != "USD" {
            let live = rate(from: "USD", to: code)
            if live.isFinite, live > 0 {
                table[code] = live
            } else if let fallback = Self.defaultUnitsPerUSD[code] {
                table[code] = fallback
            }
        }
        return table
    }

    private func snapshot(on date: Date, calendar: Calendar = .current) -> ExchangeRateSnapshot? {
        guard !exchangeRateHistory.isEmpty else { return nil }
        let targetDay = Self.localDayKey(for: date, calendar: calendar)
        var low = 0
        var high = exchangeRateHistory.count - 1
        var match: Int?
        while low <= high {
            let mid = low + (high - low) / 2
            if exchangeRateHistory[mid].day <= targetDay {
                match = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return exchangeRateHistory[match ?? 0]
    }

    public func rate(from source: String, to target: String, on date: Date, calendar: Calendar = .current) -> Double {
        guard source != target else { return 1.0 }
        guard historicalFXMode == .transactionDate,
              let snap = snapshot(on: date, calendar: calendar) else {
            return rate(from: source, to: target)
        }
        let sourcePerUSD = snap.unitsPerUSD[source] ?? Self.defaultUnitsPerUSD[source]
        let targetPerUSD = snap.unitsPerUSD[target] ?? Self.defaultUnitsPerUSD[target]
        guard let sourcePerUSD, let targetPerUSD,
              sourcePerUSD.isFinite, sourcePerUSD > 0,
              targetPerUSD.isFinite, targetPerUSD > 0 else {
            return rate(from: source, to: target)
        }
        return targetPerUSD / sourcePerUSD
    }

    private static func convertCents(_ cents: Int64, rate fxRate: Double) -> Int64 {
        guard fxRate.isFinite, fxRate > 0,
              let decimalRate = Decimal(string: String(fxRate), locale: Locale(identifier: "en_US_POSIX")) else {
            return cents >= 0 ? .max : .min
        }
        var amount = Decimal(cents) * decimalRate
        guard !amount.isNaN else { return cents >= 0 ? .max : .min }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 0, .plain)
        if rounded >= Decimal(Int64.max) { return .max }
        if rounded <= Decimal(Int64.min) { return .min }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    public func convert(_ cents: Int64, from source: String, to target: String) -> Int64 {
        guard source != target, cents != 0 else { return cents }
        return Self.convertCents(cents, rate: rate(from: source, to: target))
    }

    public func convert(
        _ cents: Int64,
        from source: String,
        to target: String,
        on date: Date,
        purchaseTotal: Int64? = nil,
        originalCurrency: String? = nil,
        originalTotal: Int64? = nil,
        calendar: Calendar = .current
    ) -> Int64 {
        guard source != target, cents != 0 else { return cents }
        if historicalFXMode == .currentRate {
            return convert(cents, from: source, to: target)
        }
        if originalCurrency == target, let originalTotal, originalTotal > 0 {
            if let purchaseTotal, purchaseTotal > 0, cents != purchaseTotal {
                var scaled = (Decimal(originalTotal) * Decimal(cents)) / Decimal(purchaseTotal)
                guard !scaled.isNaN else { return cents >= 0 ? .max : .min }
                var rounded = Decimal()
                NSDecimalRound(&rounded, &scaled, 0, .plain)
                if rounded >= Decimal(Int64.max) { return .max }
                if rounded <= Decimal(Int64.min) { return .min }
                return NSDecimalNumber(decimal: rounded).int64Value
            }
            return cents < 0 ? -originalTotal : originalTotal
        }
        return Self.convertCents(cents, rate: rate(from: source, to: target, on: date, calendar: calendar))
    }

    package mutating func changeCurrency(_ code: String) throws {
        guard Self.supportedCurrencies.contains(code) else {
            throw LedgerError.invalid("Choose a supported currency.")
        }
        guard code != currencyCode else { return }
        let oldBase = currencyCode
        let wasNewBasePinned = pinnedExchangeRateCurrencies.contains(code)
        let newBaseInOldBase = rate(from: code, to: oldBase)
        var rebased: [String: Double] = [:]
        if newBaseInOldBase.isFinite, newBaseInOldBase > 0 {
            for (currency, oldRate) in exchangeRates where currency != code && currency != oldBase {
                let nextRate = oldRate / newBaseInOldBase
                if nextRate.isFinite, nextRate > 0 {
                    rebased[currency] = nextRate
                }
            }
            if exchangeRates[code] != nil {
                let oldBaseInNewBase = 1.0 / newBaseInOldBase
                if oldBaseInNewBase.isFinite, oldBaseInNewBase > 0 {
                    rebased[oldBase] = oldBaseInNewBase
                }
            }
        }
        // Convert while the old base and its custom rates are still in effect.
        budgets = try budgets.map { budget in
            var updated = budget
            updated.limit = convert(budget.limit, from: oldBase, to: code)
            guard Budget.allowedLimits.contains(updated.limit) else {
                throw LedgerError.invalid("A budget would fall outside the supported range in \(code). Adjust its limit first.")
            }
            updated.revision = UUID()
            return updated
        }
        currencyCode = code
        exchangeRates = rebased
        pinnedExchangeRateCurrencies.remove(code)
        if wasNewBasePinned, rebased[oldBase] != nil {
            pinnedExchangeRateCurrencies.insert(oldBase)
        } else {
            pinnedExchangeRateCurrencies.remove(oldBase)
        }
    }

    package mutating func setExchangeRate(_ rate: Double, for currency: String, now: Date = .now, calendar: Calendar = .current) throws {
        guard Self.supportedCurrencies.contains(currency) else {
            throw LedgerError.invalid("Choose a supported currency.")
        }
        guard rate.isFinite, rate > 0 else {
            throw LedgerError.invalid("Enter a positive exchange rate.")
        }
        if currency == currencyCode {
            guard rate == 1.0 else {
                throw LedgerError.invalid("Base currency exchange rate must be 1.")
            }
            exchangeRates.removeValue(forKey: currency)
            pinnedExchangeRateCurrencies.remove(currency)
            return
        }
        exchangeRates[currency] = rate
        pinnedExchangeRateCurrencies.insert(currency)
        let day = Self.localDayKey(for: now, calendar: calendar)
        let liveTable = currentUnitsPerUSDTable()
        let existingToday = exchangeRateHistory.first(where: { $0.day == day })
        // Preserve today's raw market anchor if an .auto snapshot already exists for today
        // so tapping Unpin/Reset later today still restores the live market rate (V6-D08).
        let preservedSource: ExchangeRateSnapshot.Source = existingToday?.source == .auto ? .auto : .manual
        let preservedMarket: [String: Double]? = if let existingToday,
                                                    (existingToday.source == .auto || existingToday.marketUnitsPerUSD != nil) {
            existingToday.marketUnitsPerUSD ?? existingToday.unitsPerUSD
        } else {
            nil
        }
        upsertExchangeRateSnapshot(ExchangeRateSnapshot(
            day: day,
            unitsPerUSD: liveTable,
            marketUnitsPerUSD: preservedMarket,
            source: preservedSource
        ))
    }

    package mutating func resetExchangeRate(for currency: String, now: Date = .now, calendar: Calendar = .current) {
        pinnedExchangeRateCurrencies.remove(currency)
        guard currency != currencyCode else {
            exchangeRates.removeValue(forKey: currency)
            return
        }
        if let latestAuto = exchangeRateHistory.last(where: { $0.source == .auto }),
           let basePerUSD = latestAuto.marketUnitsPerUSD?[currencyCode] ?? latestAuto.unitsPerUSD[currencyCode],
           let codePerUSD = latestAuto.marketUnitsPerUSD?[currency] ?? latestAuto.unitsPerUSD[currency],
           basePerUSD.isFinite, basePerUSD > 0, codePerUSD.isFinite, codePerUSD > 0 {
            exchangeRates[currency] = basePerUSD / codePerUSD
        } else {
            exchangeRates.removeValue(forKey: currency)
        }
        // Keep today's historical snapshot in sync with the restored rate so mistyped
        // manual overrides never linger in `.transactionDate` reports after Reset.
        if !exchangeRateHistory.isEmpty {
            let day = Self.localDayKey(for: now, calendar: calendar)
            let existingToday = exchangeRateHistory.first(where: { $0.day == day })
            let preservedSource: ExchangeRateSnapshot.Source = existingToday?.source == .auto ? .auto : .manual
            let preservedMarket: [String: Double]? = if let existingToday,
                                                        (existingToday.source == .auto || existingToday.marketUnitsPerUSD != nil) {
                existingToday.marketUnitsPerUSD ?? existingToday.unitsPerUSD
            } else {
                nil
            }
            upsertExchangeRateSnapshot(ExchangeRateSnapshot(
                day: day,
                unitsPerUSD: currentUnitsPerUSDTable(),
                marketUnitsPerUSD: preservedMarket,
                source: preservedSource
            ))
        }
    }

    package mutating func setHistoricalFXMode(_ mode: HistoricalFXMode) {
        historicalFXMode = mode
    }

    package mutating func applyFXSyncSnapshot(
        _ incoming: ExchangeRateSnapshot,
        now: Date = .now,
        calendar: Calendar = .current
    ) {
        guard let clean = incoming.sanitized(supportedCurrencies: Self.supportedCurrencies) else { return }
        // Frankfurter publishes only on ECB business days; clamp live syncs to today (and never
        // earlier than the latest existing snapshot) so weekend/holiday syncs never insert before
        // a `.seeded` pre-upgrade baseline or a `.manual` weekend edit.
        let todayDay = Self.localDayKey(for: now, calendar: calendar)
        let latestExistingDay = exchangeRateHistory.last?.day ?? ""
        let effectiveDay = max(clean.day, max(todayDay, latestExistingDay))

        let priorTable = exchangeRateHistory.last?.marketUnitsPerUSD
            ?? exchangeRateHistory.last?.unitsPerUSD
            ?? currentUnitsPerUSDTable()
        var rawMarket: [String: Double] = ["USD": 1.0]
        for code in Self.supportedCurrencies where code != "USD" {
            if let synced = clean.unitsPerUSD[code], synced.isFinite, synced > 0 {
                rawMarket[code] = synced
            } else if let prev = priorTable[code], prev.isFinite, prev > 0 {
                rawMarket[code] = prev
            } else if let fallback = Self.defaultUnitsPerUSD[code] {
                rawMarket[code] = fallback
            }
        }
        let basePerUSD = rawMarket[currencyCode] ?? Self.defaultUnitsPerUSD[currencyCode] ?? 1.0
        // Update live exchangeRates for every non-pinned currency.
        for code in Self.supportedCurrencies where code != currencyCode {
            guard !pinnedExchangeRateCurrencies.contains(code) else { continue }
            if let codePerUSD = rawMarket[code], codePerUSD.isFinite, codePerUSD > 0 {
                exchangeRates[code] = basePerUSD / codePerUSD
            }
        }
        // Keep pinned currencies (including pinned "USD" on non-USD bases) consistent across both
        // live rates and the recorded snapshot, while storing the complete raw market table in
        // `marketUnitsPerUSD` so Reset/Unpin always restores exact live market rates.
        let effectiveUnitsPerUSD = pinnedExchangeRateCurrencies.isEmpty
            ? rawMarket
            : currentUnitsPerUSDTable()
        let marketOverrides: [String: Double]? = pinnedExchangeRateCurrencies.isEmpty ? nil : rawMarket
        upsertExchangeRateSnapshot(ExchangeRateSnapshot(
            day: effectiveDay,
            unitsPerUSD: effectiveUnitsPerUSD,
            marketUnitsPerUSD: marketOverrides,
            source: clean.source
        ))
    }

    private static func rateTablesEqual(_ lhs: [String: Double]?, _ rhs: [String: Double]?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case (let a?, let b?):
            return Self.supportedCurrencies.allSatisfy { code in
                switch (a[code], b[code]) {
                case (nil, nil): return true
                case (let x?, let y?): return abs(x - y) <= max(1e-9, abs(x) * 1e-9)
                default: return false
                }
            }
        default:
            return false
        }
    }

    private mutating func upsertExchangeRateSnapshot(_ snapshot: ExchangeRateSnapshot) {
        guard let clean = snapshot.sanitized(supportedCurrencies: Self.supportedCurrencies) else { return }
        if let idx = exchangeRateHistory.firstIndex(where: { $0.day == clean.day }) {
            exchangeRateHistory[idx] = clean
            return
        }
        // Skip appending a duplicate day snapshot if the preceding snapshot already has identical
        // effective rates AND (for .auto syncs) identical market rates & source.
        let insertIndex = exchangeRateHistory.firstIndex(where: { $0.day > clean.day }) ?? exchangeRateHistory.endIndex
        if insertIndex > 0 {
            let prev = exchangeRateHistory[insertIndex - 1]
            let sameEffective = Self.rateTablesEqual(prev.unitsPerUSD, clean.unitsPerUSD)
            let autoMetadataChanged = clean.source == .auto && (
                prev.source != .auto || !Self.rateTablesEqual(prev.marketUnitsPerUSD, clean.marketUnitsPerUSD)
            )
            if sameEffective && !autoMetadataChanged { return }
        }
        exchangeRateHistory.insert(clean, at: insertIndex)
    }

    /// Pure one-time migration from v1/v2 ledgers (and .mmbak imports with exchangeRates):
    /// pins existing custom rates and seeds a baseline snapshot dated `upgradeDate - 1 day`
    /// so pre-upgrade foreign-account reports stay frozen when live FX sync later runs.
    public mutating func migrateFromLegacyV2IfNeeded(
        sourceVersion: Int,
        upgradeDate: Date = .now,
        calendar: Calendar = .current
    ) {
        guard sourceVersion <= 2 else { return }
        for code in exchangeRates.keys where Self.supportedCurrencies.contains(code) && code != currencyCode {
            pinnedExchangeRateCurrencies.insert(code)
        }
        guard exchangeRateHistory.isEmpty else { return }
        let hasForeignAccounts = accounts.contains { $0.currencyCode != currencyCode }
        guard hasForeignAccounts || !exchangeRates.isEmpty else { return }
        let baselineDate = calendar.date(byAdding: .day, value: -1, to: upgradeDate) ?? upgradeDate
        let day = Self.localDayKey(for: baselineDate, calendar: calendar)
        upsertExchangeRateSnapshot(ExchangeRateSnapshot(
            day: day,
            unitsPerUSD: currentUnitsPerUSDTable(),
            source: .seeded
        ))
    }

    private static func validateMonthStartDay(_ day: Int) throws {
        guard (1...28).contains(day) else {
            throw LedgerError.invalid("Choose a month start day between 1 and 28.")
        }
    }

    package mutating func setMonthStartDay(_ day: Int) throws {
        try Self.validateMonthStartDay(day)
        monthStartDay = day
    }

    /// Returns a copy with `exchangeRateHistory` and unpinned auto-synced `exchangeRates`
    /// cleared so auto-backup content hashing ignores FX-only refreshes while preserving all
    /// user-authored ledger state (including manual pinned rate overrides).
    public func strippingExchangeRateHistory() -> Ledger {
        var copy = self
        copy.exchangeRateHistory = []
        copy.exchangeRates = copy.exchangeRates.filter { copy.pinnedExchangeRateCurrencies.contains($0.key) }
        return copy
    }

    public func validate() throws {
        try Self.validateMonthStartDay(monthStartDay)
        try CategoryGroupDefinition.validate(categories)
        guard Self.supportedCurrencies.contains(currencyCode) else { throw LedgerError.invalid("Choose a supported currency.") }
        for (code, rate) in exchangeRates {
            guard Self.supportedCurrencies.contains(code), rate.isFinite, rate > 0 else {
                throw LedgerError.invalid("Check the configured exchange rates.")
            }
            if code == currencyCode {
                guard rate == 1.0 else {
                    throw LedgerError.invalid("Base currency exchange rate must be 1.")
                }
            }
        }
        guard accounts.isEmpty || !activeAccounts.isEmpty else {
            throw LedgerError.invalid("Keep at least one active account.")
        }
        var names = Set<String>()
        var ids = retiredIDs
        try Budget.validate(budgets, categories: categories, ids: &ids)
        for account in accounts {
            if let suffix = account.last4, !(1...4).contains(suffix.count) || !suffix.allSatisfy({ $0.isLetter || $0.isNumber }) {
                throw LedgerError.invalid("Enter up to four letters or digits for the account ending.")
            }
            if !account.isDeleted {
                guard names.insert(account.name.trimmed.lowercased()).inserted else {
                    throw LedgerError.invalid("Choose a different name for this account.")
                }
            }
            guard ids.insert(account.id).inserted, !account.name.trimmed.isEmpty,
                  (-moneyLimit...moneyLimit).contains(account.openingBalance) else {
                throw LedgerError.invalid("Check the account name, unique ID and opening balance.")
            }
            guard Self.supportedCurrencies.contains(account.currencyCode) else {
                throw LedgerError.invalid("Choose a supported currency for this account.")
            }
            if let openedAt = account.openedAt, !openedAt.timeIntervalSinceReferenceDate.isFinite {
                throw LedgerError.invalid("Enter a valid opening date for this account.")
            }
            if account.countTransfersAsExpense && !account.kind.supportsTransferAsExpense {
                throw LedgerError.invalid("Transfer-as-expense is only available for savings, investment, and loan accounts.")
            }
            if let expCat = account.transferExpenseCategory {
                let parts = expCat.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
                guard !expCat.isEmpty,
                      (1...2).contains(parts.count),
                      parts.allSatisfy({ !$0.isEmpty && $0 == $0.trimmed && !Purchase.isUncategorizedCategory($0) }) else {
                    throw LedgerError.invalid("Choose a valid expense category for transfer-as-expense.")
                }
            }
            if let ccConfig = account.creditCardConfig {
                guard account.kind == .creditCard else {
                    throw LedgerError.invalid("Credit card settings only apply to credit card accounts.")
                }
                try ccConfig.validate()
            }
            if let loanConfig = account.loanConfig {
                guard account.kind == .loan else {
                    throw LedgerError.invalid("Loan settings only apply to loan accounts.")
                }
                try loanConfig.validate()
            }
        }
        let accountIDs = Set(accounts.map(\.id))
        let accountKinds = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.kind) })
        let accountCurrencies = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.currencyCode) })
        let activeIDs = Set(activeAccounts.map(\.id))
        if let defaultShortcutAccountID {
            guard let shortcutAccount = accounts.first(where: { $0.id == defaultShortcutAccountID }),
                  !shortcutAccount.isDeleted, !shortcutAccount.isArchived, shortcutAccount.displayAtShortcut else {
                throw LedgerError.invalid("The default shortcut account must be an active account enabled for Shortcuts.")
            }
        }
        for valuation in investmentValuations {
            try valuation.validate(accountKinds: accountKinds, ids: &ids)
        }
        var charges: Int128 = 0
        for adjustment in balanceAdjustments {
            try adjustment.validate(accountKinds: accountKinds, ids: &ids)
            charges += Int128(adjustment.deltaCents.magnitude)
        }
        for schedule in schedules {
            try schedule.validate(accounts: schedule.isActive ? activeIDs : accountIDs,
                                  currencies: accountCurrencies, ids: &ids)
        }
        for purchase in purchases {
            try purchase.validate(accounts: accountIDs, ids: &ids)
            let purchaseCurrency = accountCurrencies[purchase.accountID]
            if purchase.kind == .transfer,
               let destID = purchase.destinationAccountID,
               purchaseCurrency != accountCurrencies[destID] {
                guard purchase.destinationTotal != nil else {
                    throw LedgerError.invalid("Enter the destination amount for a cross-currency transfer.")
                }
            }
            for payment in purchase.repayments where accountCurrencies[payment.accountID] != purchaseCurrency {
                guard payment.creditedAmount != nil else {
                    throw LedgerError.invalid("Enter the credited amount for a cross-currency repayment.")
                }
            }
            charges += Int128(max(purchase.total, purchase.destinationTotal ?? 0))
        }
        guard charges <= Self.chargeLimitAllowingForOpeningBalance else {
            throw LedgerError.invalid("The ledger is too large to calculate balances safely.")
        }
        let allAccountsByID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let activeLiquidAccountsByID = Dictionary(
            uniqueKeysWithValues: activeAccounts.filter { $0.kind.isLiquid }.map { ($0.id, $0) }
        )
        var reservedByAccount: [UUID: Int128] = [:]
        for goal in savingsGoals {
            try goal.validate(activeLiquidAccounts: activeLiquidAccountsByID, allAccounts: allAccountsByID, ids: &ids)
            if goal.status == .active {
                for allocation in goal.allocations {
                    reservedByAccount[allocation.accountID, default: 0] += Int128(allocation.reservedCents)
                }
            }
        }
        for (accountID, reserved) in reservedByAccount where reserved > 0 {
            let balance = Int128(cashFlowBalance(for: accountID))
            if reserved > max(Int128(0), balance) {
                let name = allAccountsByID[accountID]?.name ?? "This account"
                throw LedgerError.invalid("\(name) has savings goal funds reserved that exceed its available balance.")
            }
        }
    }

    package mutating func saveBudget(_ budget: Budget) throws {
        guard let index = budgets.firstIndex(where: { $0.id == budget.id }) else {
            guard !retiredIDs.contains(budget.id) else { throw LedgerError.staleEdit }
            budgets.append(budget)
            return
        }
        guard budgets[index] != budget else { return }
        guard budgets[index].revision == budget.revision else { throw LedgerError.staleEdit }
        budgets[index] = budget
        budgets[index].revision = UUID()
    }

    package mutating func deleteBudget(id: UUID) throws {
        guard let index = budgets.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        budgets.remove(at: index)
        retiredIDs.insert(id)
    }

    package mutating func saveInvestmentValuation(_ valuation: InvestmentValuation) throws {
        guard let account = accounts.first(where: { $0.id == valuation.accountID && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard account.kind == .investment else {
            throw LedgerError.invalid("Valuations can only be recorded on investment accounts.")
        }
        guard let index = investmentValuations.firstIndex(where: { $0.id == valuation.id }) else {
            guard !retiredIDs.contains(valuation.id) else { throw LedgerError.staleEdit }
            investmentValuations.append(valuation)
            return
        }
        guard investmentValuations[index] != valuation else { return }
        guard investmentValuations[index].revision == valuation.revision,
              investmentValuations[index].accountID == valuation.accountID else {
            throw LedgerError.staleEdit
        }
        investmentValuations[index] = valuation
        investmentValuations[index].revision = UUID()
    }

    package mutating func deleteInvestmentValuation(id: UUID) throws {
        guard let index = investmentValuations.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        investmentValuations.remove(at: index)
        retiredIDs.insert(id)
    }

    package mutating func save(_ account: Account) throws {
        var sanitized = account
        if !sanitized.kind.supportsTransferAsExpense {
            sanitized.countTransfersAsExpense = false
            sanitized.transferExpenseCategory = nil
        } else if let rawCat = sanitized.transferExpenseCategory {
            sanitized.transferExpenseCategory = canonicalCategory(for: rawCat, kind: .expense)
        }
        if sanitized.kind != .creditCard {
            sanitized.creditCardConfig = nil
        } else if sanitized.creditCardConfig?.isEmpty == true {
            sanitized.creditCardConfig = nil
        }
        if sanitized.kind != .loan {
            sanitized.loanConfig = nil
        } else if var loan = sanitized.loanConfig, loan.interestMethod != .reducingBalance {
            loan.interestAccrual = .off
            loan.interestBillingDay = nil
            sanitized.loanConfig = loan
        }
        guard let index = accounts.firstIndex(where: { $0.id == sanitized.id }) else {
            accounts.append(sanitized)
            return
        }
        guard !accounts[index].isDeleted else { throw LedgerError.unknownAccount }
        guard accounts[index] != sanitized else { return }
        guard accounts[index].revision == sanitized.revision else { throw LedgerError.staleEdit }
        if accounts[index].currencyCode != sanitized.currencyCode, hasActivity(for: sanitized.id) {
            throw LedgerError.invalid("This account’s currency is in use by transactions, repayments, schedules, savings goals or investment valuations.")
        }
        if accounts[index].kind == .investment, sanitized.kind != .investment, hasInvestmentValuations(for: sanitized.id) {
            throw LedgerError.invalid("Remove investment valuations before changing this account’s type.")
        }
        if accounts[index].kind == .loan, sanitized.kind != .loan, hasBalanceAdjustments(for: sanitized.id) {
            throw LedgerError.invalid("This loan’s type can’t be changed while it has balance sync adjustments.")
        }
        if accounts[index].kind != sanitized.kind, !sanitized.kind.isLiquid, reservedAmount(for: sanitized.id) > 0 {
            throw LedgerError.invalid("Release or withdraw savings goals reserved in this account before changing its type.")
        }
        var next = self
        next.accounts[index] = sanitized
        next.accounts[index].revision = UUID()
        if (!sanitized.displayAtShortcut || sanitized.isArchived || sanitized.isDeleted),
           next.defaultShortcutAccountID == sanitized.id {
            next.defaultShortcutAccountID = nil
        }
        try next.ensureReservesBacked(for: [sanitized.id])
        self = next
    }

    package mutating func reorderAccountGroups(_ order: [AccountKind]) throws {
        guard order.count == AccountKind.allCases.count, Set(order) == Set(AccountKind.allCases) else {
            throw LedgerError.invalid("Include each account type exactly once.")
        }
        accountGroupOrder = order
    }

    package mutating func setAccountTransferAsExpense(_ enabled: Bool, category: String? = nil, id: UUID) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard accounts[index].kind.supportsTransferAsExpense else {
            throw LedgerError.invalid("Transfer-as-expense is only available for savings, investment, and loan accounts.")
        }
        accounts[index].countTransfersAsExpense = enabled
        if let category {
            accounts[index].transferExpenseCategory = canonicalCategory(for: category, kind: .expense)
        }
        accounts[index].revision = UUID()
    }

    package mutating func syncLoanBalance(
        accountID: UUID,
        targetRemainingPrincipal: Int64,
        asOf date: Date = .now,
        now: Date = .now
    ) throws {
        guard let index = accounts.firstIndex(where: { $0.id == accountID && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard accounts[index].kind == .loan else {
            throw LedgerError.invalid("Balance sync is only available for loan accounts.")
        }
        guard (0...moneyLimit).contains(targetRemainingPrincipal),
              date.timeIntervalSinceReferenceDate.isFinite,
              now.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid remaining loan balance.")
        }
        if let latestAdjustment = balanceAdjustments.filter({ $0.accountID == accountID }).map(\.date).max(),
           date < latestAdjustment {
            throw LedgerError.invalid("Choose a sync date on or after the latest loan balance sync.")
        }
        if let lastSynced = accounts[index].loanConfig?.lastSyncedAt, date < lastSynced {
            throw LedgerError.invalid("Choose a sync date on or after the previous loan balance sync.")
        }
        let targetBalance: Int64 = -targetRemainingPrincipal
        let currentBalance = cashFlowBalance(for: accountID, through: date)
        let delta = Int128(targetBalance) - Int128(currentBalance)
        guard delta >= Int128(-moneyLimit), delta <= Int128(moneyLimit) else {
            throw LedgerError.invalid("Synced balance falls outside the supported amount range.")
        }
        if delta != 0 {
            balanceAdjustments.append(BalanceAdjustment(
                accountID: accountID,
                date: date,
                deltaCents: Int64(delta),
                reason: .loanSync,
                createdAt: now
            ))
        }
        if var config = accounts[index].loanConfig {
            config.lastSyncedAt = date
            accounts[index].loanConfig = config
        } else {
            accounts[index].loanConfig = LoanConfig(interestMethod: .simple, lastSyncedAt: date)
        }
        accounts[index].revision = UUID()
    }

    package mutating func updateLoanRate(accountID: UUID, newRate: Double, effectiveDate: Date = .now, note: String? = nil) throws {
        guard let index = accounts.firstIndex(where: { $0.id == accountID && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard accounts[index].kind == .loan else {
            throw LedgerError.invalid("Interest rates only apply to loan accounts.")
        }
        let change = LoanRateChange(effectiveDate: effectiveDate, annualInterestRate: newRate, note: note)
        try change.validate()
        let currentBal = cashFlowBalance(for: accountID)
        let inferredPrincipal: Int64 = currentBal < 0 ? min(moneyLimit, Int64(clamping: currentBal.magnitude)) : 1
        var config = accounts[index].loanConfig ?? LoanConfig(
            interestMethod: .reducingBalance,
            originalPrincipal: inferredPrincipal,
            annualInterestRate: 0
        )
        if config.interestMethod == .simple {
            config.interestMethod = .reducingBalance
            if config.originalPrincipal <= 0 {
                config.originalPrincipal = inferredPrincipal
            }
        }
        if config.rateHistory.isEmpty, config.annualInterestRate > 0 {
            let baselineDate = min(config.startDate ?? effectiveDate, effectiveDate).addingTimeInterval(-1)
            config.rateHistory.append(LoanRateChange(
                effectiveDate: baselineDate,
                annualInterestRate: config.annualInterestRate,
                note: "Initial rate"
            ))
        }
        config.rateHistory.append(change)
        config.annualInterestRate = config.currentAnnualRate
        accounts[index].loanConfig = config
        accounts[index].revision = UUID()
    }

    package mutating func setDefaultShortcutAccount(_ id: UUID?) throws {
        if let id {
            guard let account = accounts.first(where: { $0.id == id && !$0.isDeleted && !$0.isArchived }) else {
                throw LedgerError.unknownAccount
            }
            guard account.displayAtShortcut else {
                throw LedgerError.invalid("Enable Shortcuts for \(account.name) before setting it as your default shortcut account.")
            }
        }
        defaultShortcutAccountID = id
    }

    package mutating func setAccountDisplayAtShortcut(_ enabled: Bool, id: UUID) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard accounts[index].displayAtShortcut != enabled else { return }
        accounts[index].displayAtShortcut = enabled
        accounts[index].revision = UUID()
        if !enabled && defaultShortcutAccountID == id {
            defaultShortcutAccountID = nil
        }
    }

    package mutating func setAccountArchived(_ archived: Bool, id: UUID) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard accounts[index].isArchived != archived else { return }
        if archived && reservedAmount(for: id) > 0 {
            throw LedgerError.invalid("Release or withdraw savings goals reserved in this account before archiving it.")
        }
        guard !archived || canArchiveAccount(id: id) else {
            throw LedgerError.invalid("Keep at least one active account.")
        }
        accounts[index].isArchived = archived
        accounts[index].revision = UUID()
        if archived {
            pauseSchedules(using: id)
            if defaultShortcutAccountID == id {
                defaultShortcutAccountID = nil
            }
        }
    }

    package mutating func reorderAccounts(ids: [UUID]) throws {
        let indices = accounts.indices.filter { !accounts[$0].isDeleted && !accounts[$0].isArchived }
        let byID = Dictionary(uniqueKeysWithValues: indices.map { (accounts[$0].id, accounts[$0]) })
        guard ids.count == indices.count, Set(ids) == Set(byID.keys) else {
            throw LedgerError.invalid("Include each active account exactly once.")
        }
        for (index, id) in zip(indices, ids) {
            if let account = byID[id] { accounts[index] = account }
        }
    }

    package mutating func deleteAccount(id: UUID) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        if reservedAmount(for: id) > 0 {
            throw LedgerError.invalid("Release or withdraw savings goals reserved in this account before deleting it.")
        }
        guard canDeleteAccount(id: id) else {
            throw LedgerError.invalid("Keep at least one active account.")
        }
        accounts[index].isDeleted = true
        accounts[index].revision = UUID()
        pauseSchedules(using: id)
        if defaultShortcutAccountID == id {
            defaultShortcutAccountID = nil
        }
    }

    package mutating func save(_ purchase: Purchase, now: Date = .now) throws {
        var next = self
        var affected: [UUID] = [purchase.accountID]
        if let dest = purchase.destinationAccountID { affected.append(dest) }

        guard let index = next.purchases.firstIndex(where: { $0.id == purchase.id }) else {
            guard purchase.repayments.isEmpty else { throw LedgerError.staleEdit }
            var created = purchase
            created.createdAt = purchase.createdAt ?? now
            created.updatedAt = purchase.updatedAt ?? now
            next.purchases.append(created)
            try next.ensureReservesBacked(for: affected)
            self = next
            return
        }
        let old = next.purchases[index]
        var normalized = purchase
        normalized.createdAt = old.createdAt
        normalized.updatedAt = old.updatedAt
        guard old != normalized else { return }
        guard old.revision == purchase.revision, old.repayments == purchase.repayments else {
            throw LedgerError.staleEdit
        }
        if !old.repayments.isEmpty {
            let lockedFieldChanged = old.kind != purchase.kind ||
                old.destinationAccountID != purchase.destinationAccountID ||
                old.total != purchase.total ||
                old.accountID != purchase.accountID ||
                old.date != purchase.date ||
                old.originalCurrency != purchase.originalCurrency ||
                old.originalTotal != purchase.originalTotal ||
                old.exchangeRate != purchase.exchangeRate ||
                old.destinationTotal != purchase.destinationTotal
            let updatedShareIDs = Set(purchase.shares.map(\.id))
            let removedRepaidFriend = old.repayments.contains { !updatedShareIDs.contains($0.shareID) }
            if lockedFieldChanged || removedRepaidFriend {
                throw old.paymentBlock
            }
        }
        affected.append(old.accountID)
        if let oldDest = old.destinationAccountID { affected.append(oldDest) }
        next.purchases[index] = purchase
        next.purchases[index].createdAt = old.createdAt
        next.purchases[index].updatedAt = now
        next.purchases[index].scheduledOccurrence = old.scheduledOccurrence
        next.purchases[index].revision = UUID()
        try next.ensureReservesBacked(for: affected)
        self = next
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = purchases.firstIndex(where: { $0.id == id }) else { throw LedgerError.unknownPurchase }
        return index
    }

    package mutating func clearTransactions() {
        retiredIDs.formUnion(purchases.map(\.id))
        purchases.removeAll()
        if !balanceAdjustments.isEmpty {
            var deltaByAccount: [UUID: Int128] = [:]
            for adjustment in balanceAdjustments {
                deltaByAccount[adjustment.accountID, default: 0] += Int128(adjustment.deltaCents)
            }
            for index in accounts.indices {
                guard let delta = deltaByAccount[accounts[index].id], delta != 0 else { continue }
                let folded = Int128(accounts[index].openingBalance) + delta
                let clamped = max(Int128(-moneyLimit), min(Int128(moneyLimit), folded))
                accounts[index].openingBalance = Int64(clamped)
                accounts[index].revision = UUID()
            }
            retiredIDs.formUnion(balanceAdjustments.map(\.id))
            balanceAdjustments.removeAll()
        }
        var preservedGoals: [SavingsGoal] = []
        for var goal in savingsGoals {
            retiredIDs.formUnion(goal.events.map(\.id))
            if goal.status == .active {
                goal.allocations = []
                goal.events = []
                goal.finalSavedCents = 0
                goal.closedAt = nil
                goal.closedSummary = nil
                goal.revision = UUID()
                preservedGoals.append(goal)
            } else {
                retiredIDs.insert(goal.id)
            }
        }
        savingsGoals = preservedGoals
        retiredIDs.formUnion(investmentValuations.map(\.id))
        investmentValuations.removeAll()
    }

    package mutating func deletePurchase(id: UUID) throws {
        var next = self
        let index = try next.index(of: id)
        guard next.purchases[index].repayments.isEmpty else { throw next.purchases[index].paymentBlock }
        let removed = next.purchases.remove(at: index)
        next.retiredIDs.insert(id)
        var affected = [removed.accountID]
        if let dest = removed.destinationAccountID { affected.append(dest) }
        try next.ensureReservesBacked(for: affected)
        self = next
    }

    package mutating func record(_ payment: Repayment, for id: UUID, settleShare: Bool = false, now: Date = .now) throws {
        let index = try index(of: id)
        if let existing = purchases[index].repayments.first(where: { $0.id == payment.id }) {
            guard existing == payment else { throw LedgerError.duplicatePayment }
            if settleShare, let shareIndex = purchases[index].shares.firstIndex(where: { $0.id == payment.shareID }),
               !purchases[index].shares[shareIndex].isSettled {
                purchases[index].shares[shareIndex].isSettled = true
                purchases[index].updatedAt = now
                purchases[index].revision = UUID()
            }
            return
        }
        guard !retiredIDs.contains(payment.id) else { throw LedgerError.duplicatePayment }
        purchases[index].repayments.append(payment)
        if settleShare, let shareIndex = purchases[index].shares.firstIndex(where: { $0.id == payment.shareID }) {
            purchases[index].shares[shareIndex].isSettled = true
        }
        purchases[index].updatedAt = now
        purchases[index].revision = UUID()
    }

    package mutating func setSettled(_ settled: Bool, for shareID: UUID, in purchaseID: UUID, now: Date = .now) throws {
        let index = try index(of: purchaseID)
        guard let shareIndex = purchases[index].shares.firstIndex(where: { $0.id == shareID }) else {
            throw LedgerError.invalid("This friend share no longer exists on the purchase.")
        }
        purchases[index].shares[shareIndex].isSettled = settled
        purchases[index].updatedAt = now
        purchases[index].revision = UUID()
    }

    package mutating func undo(repaymentID: UUID, for id: UUID, now: Date = .now) throws {
        var next = self
        let index = try next.index(of: id)
        guard let row = next.purchases[index].repayments.firstIndex(where: { $0.id == repaymentID }) else {
            throw LedgerError.unknownPayment
        }
        let removed = next.purchases[index].repayments.remove(at: row)
        if let shareIndex = next.purchases[index].shares.firstIndex(where: { $0.id == removed.shareID }) {
            next.purchases[index].shares[shareIndex].isSettled = false
        }
        next.retiredIDs.insert(repaymentID)
        next.purchases[index].updatedAt = now
        next.purchases[index].revision = UUID()
        try next.ensureReservesBacked(for: [removed.accountID])
        self = next
    }
}

private extension Purchase {
    var paymentBlock: LedgerError {
        let repaidShareIDs = Set(repayments.map(\.shareID))
        return .linkedPayments(friends: shares.filter { repaidShareIDs.contains($0.id) }.map(\.name))
    }
}

extension Ledger {
    public func purchaseCount(usingCategoryPrefix parent: String, kind: Purchase.Kind) -> Int {
        purchases.count { $0.kind == kind && ($0.category == parent || $0.category.hasPrefix(parent + "/")) }
    }

    public func purchaseCount(usingExactCategory path: String, kind: Purchase.Kind) -> Int {
        purchases.count { $0.kind == kind && $0.category == path }
    }

    public func scheduleCount(usingCategoryPrefix parent: String, kind: Purchase.Kind) -> Int {
        schedules.count { $0.kind == kind && ($0.category == parent || $0.category.hasPrefix(parent + "/")) }
    }

    private func groupIndex(_ id: UUID) throws -> Int {
        guard let index = categories.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        return index
    }

    private mutating func setGroups(_ groups: [CategoryGroupDefinition]) throws {
        try CategoryGroupDefinition.validate(groups)
        categories = groups
    }

    private mutating func cascade(_ change: CategoryChange) -> CategoryChange {
        guard change.source != change.destination else { return change }
        var change = change
        for index in purchases.indices where purchases[index].kind == change.kind {
            let old = purchases[index].category
            change.apply(to: &purchases[index])
            if purchases[index].category != old {
                let revision = UUID()
                change.revisions[purchases[index].id] = (purchases[index].revision, revision)
                purchases[index].revision = revision
            }
        }
        for index in schedules.indices where schedules[index].kind == change.kind {
            let old = schedules[index].category
            guard let updated = change.replacement(for: old) else { continue }
            schedules[index].category = updated
            if schedules[index].title == old { schedules[index].title = updated }
            schedules[index].revision = UUID()
        }
        if change.kind == .expense {
            for index in accounts.indices {
                let candidate: String? = accounts[index].countTransfersAsExpense
                    ? accounts[index].effectiveTransferExpenseCategory
                    : accounts[index].transferExpenseCategory
                if let candidate, let updated = change.replacement(for: candidate) {
                    accounts[index].transferExpenseCategory = updated
                    accounts[index].revision = UUID()
                }
            }
        }
        return change
    }

    package mutating func addCategoryGroup(_ group: CategoryGroupDefinition) throws {
        try setGroups(categories + [group])
    }

    package mutating func updateCategoryGroup(id: UUID, name: String, icon: String) throws -> CategoryChange {
        let index = try groupIndex(id)
        let group = categories[index]
        var groups = categories
        groups[index].name = name.trimmed
        groups[index].icon = icon.trimmed
        try setGroups(groups)
        if group.kind == .expense, group.name != groups[index].name,
           let budget = budgets.firstIndex(where: { $0.category?.lowercased() == group.name.lowercased() }) {
            budgets[budget].category = groups[index].name
            budgets[budget].revision = UUID()
        }
        return cascade(CategoryChange(kind: group.kind, source: group.name, destination: name.trimmed, preserveChildren: true))
    }

    package mutating func addSubcategory(_ name: String, toGroupID id: UUID) throws {
        var groups = categories
        groups[try groupIndex(id)].subcategories.append(name.trimmed)
        try setGroups(groups)
    }

    package mutating func renameSubcategory(from old: String, to name: String, inGroupID id: UUID) throws -> CategoryChange {
        let index = try groupIndex(id)
        let group = categories[index]
        guard let child = group.subcategories.firstIndex(of: old) else { throw LedgerError.staleEdit }
        var groups = categories
        groups[index].subcategories[child] = name.trimmed
        for disIdx in groups[index].disabledSubcategories.indices where groups[index].disabledSubcategories[disIdx].caseInsensitiveCompare(old) == .orderedSame {
            groups[index].disabledSubcategories[disIdx] = name.trimmed
        }
        try setGroups(groups)
        return cascade(CategoryChange(kind: group.kind, source: group.name + "/" + old,
                                      destination: group.name + "/" + name.trimmed))
    }

    package mutating func deleteSubcategory(_ name: String, inGroupID id: UUID, replacement: String? = nil, keepHistory: Bool = false) throws -> CategoryChange {
        let index = try groupIndex(id)
        let group = categories[index]
        guard let child = group.subcategories.firstIndex(of: name) else { throw LedgerError.staleEdit }
        var groups = categories
        groups[index].subcategories.remove(at: child)
        groups[index].disabledSubcategories.removeAll { $0.caseInsensitiveCompare(name) == .orderedSame }
        let fullPath = group.name + "/" + name
        if keepHistory {
            try setGroups(groups)
            return .none(kind: group.kind, path: fullPath)
        }
        return try removePath(fullPath, kind: group.kind, remaining: groups,
                              replacement: replacement ?? (group.isDisabled ? nil : group.name))
    }

    package mutating func deleteCategoryGroup(id: UUID, replacement: String? = nil, keepHistory: Bool = false) throws -> CategoryChange {
        var groups = categories
        let group = groups.remove(at: try groupIndex(id))
        let change: CategoryChange
        if keepHistory {
            try setGroups(groups)
            change = .none(kind: group.kind, path: group.name)
        } else {
            change = try removePath(group.name, kind: group.kind, remaining: groups, replacement: replacement)
        }
        if group.kind == .expense,
           let budget = budgets.first(where: { $0.category?.lowercased() == group.name.lowercased() }) {
            try deleteBudget(id: budget.id)
        }
        return change
    }

    package mutating func setCategoryGroupDisabled(_ disabled: Bool, id: UUID) throws {
        let index = try groupIndex(id)
        var groups = categories
        groups[index].isDisabled = disabled
        try setGroups(groups)
    }

    package mutating func setSubcategoryDisabled(_ disabled: Bool, name: String, inGroupID id: UUID) throws {
        let index = try groupIndex(id)
        guard let canonical = categories[index].subcategories.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw LedgerError.staleEdit
        }
        var groups = categories
        if disabled {
            if !groups[index].isSubcategoryDisabled(canonical) {
                groups[index].disabledSubcategories.append(canonical)
            }
        } else {
            groups[index].disabledSubcategories.removeAll { $0.caseInsensitiveCompare(canonical) == .orderedSame }
        }
        try setGroups(groups)
    }

    private mutating func removePath(_ path: String, kind: Purchase.Kind, remaining: [CategoryGroupDefinition],
                                     replacement: String?) throws -> CategoryChange {
        let choices = remaining
            .filter { $0.kind == kind && !$0.isDisabled }
            .flatMap { group in [group.name] + group.enabledSubcategories.map { group.name + "/" + $0 } }
        guard let first = choices.first else { throw LedgerError.invalid("Keep at least one category of this kind.") }
        let destination = replacement?.trimmed ?? first
        guard choices.contains(destination),
              replacement != nil || (purchaseCount(usingCategoryPrefix: path, kind: kind) == 0 &&
                                     scheduleCount(usingCategoryPrefix: path, kind: kind) == 0) else {
            throw LedgerError.invalid("Choose another category for the affected transactions or schedules.")
        }
        try setGroups(remaining)
        return cascade(CategoryChange(kind: kind, source: path, destination: destination))
    }

    package mutating func reorderCategoryGroups(kind: Purchase.Kind, ids: [UUID]) throws {
        let indices = categories.indices.filter { categories[$0].kind == kind }
        let groups = Dictionary(uniqueKeysWithValues: indices.map { (categories[$0].id, categories[$0]) })
        guard kind != .transfer, ids.count == indices.count, Set(ids) == Set(groups.keys) else {
            throw LedgerError.invalid("Include each category exactly once.")
        }
        for (index, group) in zip(indices, ids.compactMap({ groups[$0] })) {
            categories[index] = group
        }
    }

    package mutating func reorderSubcategories(_ subcategories: [String], inGroupID id: UUID) throws {
        let index = try groupIndex(id)
        let current = categories[index].subcategories
        guard subcategories.count == current.count, Set(subcategories) == Set(current) else {
            throw LedgerError.invalid("Include each subcategory exactly once.")
        }
        categories[index].subcategories = subcategories
    }
}

extension Ledger {
    private mutating func pauseSchedules(using accountID: UUID) {
        for index in schedules.indices where schedules[index].isActive &&
            (schedules[index].accountID == accountID || schedules[index].destinationAccountID == accountID) {
            schedules[index].isActive = false
            schedules[index].revision = UUID()
        }
    }

    package mutating func saveSchedule(_ schedule: RecurringSchedule, calendar: Calendar = .current) throws {
        var draft = schedule
        guard draft.nextDueDate.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid next due date.")
        }
        if let index = schedules.firstIndex(where: { $0.id == draft.id }) {
            let current = schedules[index]
            guard current != draft else { return }
            guard draft.revision == current.revision, draft.handledOccurrenceKeys == current.handledOccurrenceKeys,
                  draft.completedInstallments == current.completedInstallments else { throw LedgerError.staleEdit }
            if draft.nextDueDate != current.nextDueDate,
               let last = current.handledOccurrenceKeys.max(),
               draft.occurrenceKey(for: draft.nextDueDate, calendar: calendar) <= last {
                throw LedgerError.invalid("Choose a date after the last posted or skipped occurrence.")
            }
            draft.revision = UUID()
            schedules[index] = draft
        } else {
            guard !retiredIDs.contains(draft.id) else { throw LedgerError.staleEdit }
            schedules.append(draft)
        }
    }

    package mutating func deleteSchedule(id: UUID) throws {
        guard let index = schedules.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        schedules.remove(at: index)
        retiredIDs.insert(id)
    }

    private func scheduleIndex(_ id: UUID, occurrenceDate: Date, calendar: Calendar) throws -> (Int, String) {
        guard let index = schedules.firstIndex(where: { $0.id == id }),
              occurrenceDate.timeIntervalSinceReferenceDate.isFinite else { throw LedgerError.staleEdit }
        let schedule = schedules[index]
        let key = schedule.occurrenceKey(for: occurrenceDate, calendar: calendar)
        guard schedule.handledOccurrenceKeys.contains(key) ||
                (schedule.isActive && !schedule.isFinished(calendar: calendar) &&
                 calendar.isDate(occurrenceDate, inSameDayAs: schedule.nextDueDate)) else {
            throw LedgerError.staleEdit
        }
        return (index, key)
    }

    private mutating func applyPostDueOccurrence(
        scheduleID: UUID, occurrenceDate: Date, overrideAmount: Int64? = nil,
        overrideDestinationAmount: Int64? = nil, overrideDate: Date? = nil, calendar: Calendar = .current
    ) throws -> Purchase {
        let (index, key) = try scheduleIndex(scheduleID, occurrenceDate: occurrenceDate, calendar: calendar)
        let schedule = schedules[index]
        let occurrence = "\(scheduleID.uuidString)/\(key)"
        if schedule.handledOccurrenceKeys.contains(key) {
            // A skipped occurrence or a deleted posting must never be recreated.
            guard let posted = purchases.first(where: { $0.scheduledOccurrence == occurrence }) else {
                throw LedgerError.staleEdit
            }
            return posted
        }
        let amount = overrideAmount ?? schedule.amount
        let credit = overrideDestinationAmount ?? schedule.destinationAmount
        let date = overrideDate ?? schedule.nextDueDate
        guard (1...moneyLimit).contains(amount), date.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Check the transaction amount and date.")
        }
        if let credit {
            guard schedule.destinationAmount != nil, (1...moneyLimit).contains(credit) else {
                throw LedgerError.invalid("Check the destination amount for this transfer.")
            }
        }
        var purchase = Purchase(
            kind: schedule.kind, title: schedule.title, category: schedule.category, accountID: schedule.accountID,
            destinationAccountID: schedule.destinationAccountID, total: amount, date: date,
            exchangeRate: credit.map { Double($0) / Double(amount) }, destinationTotal: credit,
            createdAt: .now, updatedAt: .now
        )
        purchase.scheduledOccurrence = occurrence
        try schedules[index].advance(key: key, posted: true, calendar: calendar)
        purchases.append(purchase)
        return purchase
    }

    package mutating func postDueOccurrence(
        scheduleID: UUID, occurrenceDate: Date, overrideAmount: Int64? = nil,
        overrideDestinationAmount: Int64? = nil, overrideDate: Date? = nil, calendar: Calendar = .current
    ) throws -> Purchase {
        var next = self
        let purchase = try next.applyPostDueOccurrence(
            scheduleID: scheduleID, occurrenceDate: occurrenceDate,
            overrideAmount: overrideAmount, overrideDestinationAmount: overrideDestinationAmount,
            overrideDate: overrideDate, calendar: calendar
        )
        let affected = [purchase.accountID, purchase.destinationAccountID].compactMap { $0 }
        try next.ensureReservesBacked(for: affected)
        self = next
        return purchase
    }

    package mutating func skipDueOccurrence(
        scheduleID: UUID, occurrenceDate: Date, calendar: Calendar = .current
    ) throws {
        let (index, key) = try scheduleIndex(scheduleID, occurrenceDate: occurrenceDate, calendar: calendar)
        guard !schedules[index].handledOccurrenceKeys.contains(key) else { return }
        try schedules[index].advance(key: key, posted: false, calendar: calendar)
    }

    package mutating func processAutoPostSchedules(asOf date: Date, calendar: Calendar) throws -> [Purchase] {
        var posted: [Purchase] = []
        // Bound a single catch-up pass even for an imported, decades-old weekly plan.
        for index in schedules.indices where schedules[index].autoPost {
            while schedules[index].isActive && posted.count < 500 {
                let due = schedules[index].nextDueDate
                guard calendar.compare(due, to: date, toGranularity: .day) != .orderedDescending,
                      !schedules[index].isFinished(calendar: calendar) else { break }
                var candidate = self
                let purchase = try candidate.applyPostDueOccurrence(
                    scheduleID: schedules[index].id, occurrenceDate: due, calendar: calendar
                )
                let affected = [purchase.accountID, purchase.destinationAccountID].compactMap { $0 }
                if candidate.hasReserveBreach(for: affected) {
                    // Defer this schedule to DueQueueBanner instead of rolling back unrelated due schedules.
                    break
                }
                guard candidate.schedules[index].nextDueDate > due else { throw LedgerError.staleEdit }
                self = candidate
                posted.append(purchase)
            }
        }
        return posted
    }
}

public extension Ledger {
    var activeSavingsGoals: [SavingsGoal] {
        savingsGoals.filter { $0.status == .active }
    }

    var closedSavingsGoals: [SavingsGoal] {
        savingsGoals
            .filter { $0.status != .active }
            .sorted { ($0.closedAt ?? .distantPast) > ($1.closedAt ?? .distantPast) }
    }

    func reservedAmount(for accountID: UUID) -> Int64 {
        Int64(clamping: activeSavingsGoals.reduce(Int128(0)) { $0 + Int128($1.reservedCents(for: accountID)) })
    }

    func totalReservedInBaseCurrency() -> Int64 {
        Int64(clamping: activeSavingsGoals.reduce(Int128(0)) { partial, goal in
            partial + Int128(convert(goal.savedCents, from: goal.currencyCode, to: currencyCode))
        })
    }

    func fundingGoals(for accountID: UUID) -> [(goal: SavingsGoal, reservedCents: Int64)] {
        activeSavingsGoals.compactMap { goal in
            let reserved = goal.reservedCents(for: accountID)
            return reserved > 0 ? (goal: goal, reservedCents: reserved) : nil
        }
    }

    func goalMovements(for accountID: UUID? = nil) -> [GoalMovement] {
        let names = Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        var movements: [GoalMovement] = []
        for goal in savingsGoals {
            for event in goal.events {
                let kind: GoalMovementKind
                switch event.kind {
                case .topUp: kind = .goalReserve
                case .withdraw: kind = .goalRelease
                case .closeRelease, .closeConsolidate: continue
                }
                guard let eventAccountID = event.accountID else { continue }
                if let accountID, eventAccountID != accountID { continue }
                movements.append(GoalMovement(
                    id: event.id,
                    goalID: goal.id,
                    goalName: goal.name,
                    goalIcon: goal.icon,
                    goalColorName: goal.colorName,
                    isGoalActive: goal.status == .active,
                    accountID: eventAccountID,
                    accountName: names[eventAccountID] ?? "Unknown account",
                    currencyCode: goal.currencyCode,
                    kind: kind,
                    amount: event.amount,
                    date: event.date,
                    note: event.note
                ))
            }
        }
        return movements.sorted { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date > rhs.date }
            return lhs.id.uuidString > rhs.id.uuidString
        }
    }
}

extension Ledger {
    func hasReserveBreach(for accountIDs: some Sequence<UUID>) -> Bool {
        for accountID in Set(accountIDs) {
            let reserved = reservedAmount(for: accountID)
            guard reserved > 0 else { continue }
            let balance = cashFlowBalance(for: accountID)
            if Int128(reserved) > max(Int128(0), Int128(balance)) {
                return true
            }
        }
        return false
    }

    func ensureReservesBacked(for accountIDs: some Sequence<UUID>) throws {
        for accountID in Set(accountIDs) {
            let reserved = reservedAmount(for: accountID)
            guard reserved > 0 else { continue }
            let balance = cashFlowBalance(for: accountID)
            if Int128(reserved) > max(Int128(0), Int128(balance)) {
                let name = accounts.first(where: { $0.id == accountID })?.name ?? "This account"
                throw LedgerError.invalid("\(name) has savings goal funds reserved that exceed its remaining balance. Release funds from a savings goal first.")
            }
        }
    }

    package mutating func saveSavingsGoal(_ goal: SavingsGoal) throws {
        var draft = goal
        draft.name = draft.name.trimmed
        try draft.validate()

        var next = self
        if let index = next.savingsGoals.firstIndex(where: { $0.id == draft.id }) {
            let current = next.savingsGoals[index]
            guard current != draft else { return }
            guard current.revision == draft.revision,
                  current.allocations == draft.allocations,
                  current.events == draft.events,
                  current.status == draft.status,
                  current.closedAt == draft.closedAt,
                  current.closedSummary == draft.closedSummary,
                  current.finalSavedCents == draft.finalSavedCents else {
                throw LedgerError.staleEdit
            }
            if current.currencyCode != draft.currencyCode,
               (!current.allocations.isEmpty || !current.events.isEmpty) {
                throw LedgerError.invalid("Goal currency cannot be changed after funds have been moved.")
            }
            draft.revision = UUID()
            next.savingsGoals[index] = draft
        } else {
            guard !next.retiredIDs.contains(draft.id) else { throw LedgerError.staleEdit }
            guard draft.status == .active, draft.allocations.isEmpty, draft.events.isEmpty,
                  draft.finalSavedCents == 0, draft.closedAt == nil else {
                throw LedgerError.invalid("New savings goals must start active with no allocations or events.")
            }
            next.savingsGoals.append(draft)
        }
        try next.validate()
        self = next
    }

    package mutating func deleteSavingsGoal(id: UUID) throws {
        guard let index = savingsGoals.firstIndex(where: { $0.id == id }) else {
            throw LedgerError.staleEdit
        }
        let removed = savingsGoals.remove(at: index)
        retiredIDs.insert(removed.id)
        retiredIDs.formUnion(removed.events.map(\.id))
    }

    @discardableResult
    package mutating func topUpSavingsGoal(
        goalID: UUID,
        accountID: UUID,
        amount: Int64,
        date: Date = .now,
        note: String = ""
    ) throws -> GoalEvent {
        var next = self
        guard let goalIndex = next.savingsGoals.firstIndex(where: { $0.id == goalID }) else {
            throw LedgerError.invalid("This savings goal no longer exists.")
        }
        guard next.savingsGoals[goalIndex].status == .active else {
            throw LedgerError.invalid("Closed savings goals cannot be topped up.")
        }
        guard (1...moneyLimit).contains(amount), date.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a positive amount and valid date.")
        }
        guard let account = next.accounts.first(where: { $0.id == accountID && !$0.isDeleted && !$0.isArchived }) else {
            throw LedgerError.invalid("Choose an active account.")
        }
        guard account.kind.isLiquid else {
            throw LedgerError.invalid("Only liquid accounts (Bank, Wallet, Cash, Savings) can fund savings goals.")
        }
        let goalCurrency = next.savingsGoals[goalIndex].currencyCode
        guard account.currencyCode == goalCurrency else {
            throw LedgerError.invalid("Choose an account in \(goalCurrency).")
        }
        let balance = Int128(next.cashFlowBalance(for: accountID))
        let currentReserved = Int128(next.reservedAmount(for: accountID))
        let available = max(Int128(0), balance - currentReserved)
        guard Int128(amount) <= available else {
            throw LedgerError.invalid("Not enough available balance in \(account.name).")
        }
        if let allocIndex = next.savingsGoals[goalIndex].allocations.firstIndex(where: { $0.accountID == accountID }) {
            let updated = Int128(next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents) + Int128(amount)
            guard updated <= Int128(moneyLimit) else {
                throw LedgerError.invalid("This amount exceeds the supported savings goal limit.")
            }
            next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents = Int64(updated)
        } else {
            next.savingsGoals[goalIndex].allocations.append(GoalAllocation(accountID: accountID, reservedCents: amount))
        }
        let totalReserved = next.savingsGoals[goalIndex].allocations.reduce(Int128(0)) { $0 + Int128($1.reservedCents) }
        guard totalReserved <= Int128(moneyLimit) else {
            throw LedgerError.invalid("Total reserved amount in this savings goal exceeds the supported limit.")
        }
        let event = GoalEvent(kind: .topUp, accountID: accountID, amount: amount, date: date, note: note.trimmed)
        next.savingsGoals[goalIndex].events.append(event)
        next.savingsGoals[goalIndex].revision = UUID()
        try next.ensureReservesBacked(for: [accountID])
        self = next
        return event
    }

    @discardableResult
    package mutating func withdrawFromSavingsGoal(
        goalID: UUID,
        accountID: UUID,
        amount: Int64,
        date: Date = .now,
        note: String = ""
    ) throws -> GoalEvent {
        var next = self
        guard let goalIndex = next.savingsGoals.firstIndex(where: { $0.id == goalID }) else {
            throw LedgerError.invalid("This savings goal no longer exists.")
        }
        guard next.savingsGoals[goalIndex].status == .active else {
            throw LedgerError.invalid("Closed savings goals cannot be withdrawn from.")
        }
        guard (1...moneyLimit).contains(amount), date.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a positive amount and valid date.")
        }
        guard let allocIndex = next.savingsGoals[goalIndex].allocations.firstIndex(where: { $0.accountID == accountID }),
              next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents >= amount else {
            throw LedgerError.invalid("Cannot withdraw more than is reserved in this account.")
        }
        let remaining = next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents - amount
        if remaining == 0 {
            next.savingsGoals[goalIndex].allocations.remove(at: allocIndex)
        } else {
            next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents = remaining
        }
        let event = GoalEvent(kind: .withdraw, accountID: accountID, amount: amount, date: date, note: note.trimmed)
        next.savingsGoals[goalIndex].events.append(event)
        guard Self.hasNonNegativeTimeline(events: next.savingsGoals[goalIndex].events, for: accountID) else {
            throw LedgerError.invalid("Withdrawal date can’t precede the top-up funds it draws from.")
        }
        next.savingsGoals[goalIndex].revision = UUID()
        self = next
        return event
    }

    private static func hasNonNegativeTimeline(events: [GoalEvent], for accountID: UUID) -> Bool {
        let forAccount = events
            .filter { $0.accountID == accountID && ($0.kind == .topUp || $0.kind == .withdraw) }
            .sorted { lhs, rhs in
                if lhs.date != rhs.date { return lhs.date < rhs.date }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        var running: Int128 = 0
        for item in forAccount {
            switch item.kind {
            case .topUp: running += Int128(item.amount)
            case .withdraw: running -= Int128(item.amount)
            case .closeRelease, .closeConsolidate: break
            }
            if running < 0 {
                return false
            }
        }
        return true
    }

    private static func effectiveReleaseDate(_ requested: Date, after events: [GoalEvent], accountID: UUID? = nil) -> Date {
        let latest = events
            .filter { event in
                guard let accountID else { return true }
                return event.accountID == accountID && (event.kind == .topUp || event.kind == .withdraw)
            }
            .map(\.date)
            .max()
        guard let latest, requested <= latest else { return requested }
        return latest.addingTimeInterval(0.001)
    }

    package mutating func deleteGoalMovement(goalID: UUID, eventID: UUID) throws {
        var next = self
        guard let goalIndex = next.savingsGoals.firstIndex(where: { $0.id == goalID }) else {
            throw LedgerError.invalid("This savings goal no longer exists.")
        }
        guard next.savingsGoals[goalIndex].status == .active else {
            throw LedgerError.invalid("Movements on closed savings goals cannot be undone.")
        }
        guard let eventIndex = next.savingsGoals[goalIndex].events.firstIndex(where: { $0.id == eventID }) else {
            throw LedgerError.staleEdit
        }
        let event = next.savingsGoals[goalIndex].events[eventIndex]
        guard let accountID = event.accountID else {
            throw LedgerError.invalid("Only top-up and withdrawal movements can be undone.")
        }
        switch event.kind {
        case .topUp:
            // (a) Check this specific account's current allocation covers the undone top-up.
            guard let allocIndex = next.savingsGoals[goalIndex].allocations.firstIndex(where: { $0.accountID == accountID }),
                  next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents >= event.amount else {
                throw LedgerError.invalid("Can’t undo this top-up because part of its funds in this account has already been withdrawn.")
            }
            next.savingsGoals[goalIndex].events.remove(at: eventIndex)
            // (b) Chronological replay of remaining events for event.accountID in (date, id) order must never dip below 0.
            guard Self.hasNonNegativeTimeline(events: next.savingsGoals[goalIndex].events, for: accountID) else {
                throw LedgerError.invalid("Can’t undo this top-up because a later withdrawal from this account depends on it.")
            }
            let updatedReserved = next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents - event.amount
            if updatedReserved == 0 {
                next.savingsGoals[goalIndex].allocations.remove(at: allocIndex)
            } else {
                next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents = updatedReserved
            }
        case .withdraw:
            guard let account = next.accounts.first(where: { $0.id == accountID && !$0.isDeleted && !$0.isArchived }),
                  account.kind.isLiquid,
                  account.currencyCode == next.savingsGoals[goalIndex].currencyCode else {
                throw LedgerError.invalid("This account is no longer an active liquid account in \(next.savingsGoals[goalIndex].currencyCode).")
            }
            let balance = Int128(next.cashFlowBalance(for: accountID))
            let currentReserved = Int128(next.reservedAmount(for: accountID))
            let available = max(Int128(0), balance - currentReserved)
            guard Int128(event.amount) <= available else {
                throw LedgerError.invalid("Not enough available balance in \(account.name) to undo this withdrawal.")
            }
            next.savingsGoals[goalIndex].events.remove(at: eventIndex)
            if let allocIndex = next.savingsGoals[goalIndex].allocations.firstIndex(where: { $0.accountID == accountID }) {
                let updated = Int128(next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents) + Int128(event.amount)
                guard updated <= Int128(moneyLimit) else {
                    throw LedgerError.invalid("Undoing this withdrawal exceeds the supported savings goal limit.")
                }
                next.savingsGoals[goalIndex].allocations[allocIndex].reservedCents = Int64(updated)
            } else {
                next.savingsGoals[goalIndex].allocations.append(GoalAllocation(accountID: accountID, reservedCents: event.amount))
            }
            let totalReserved = next.savingsGoals[goalIndex].allocations.reduce(Int128(0)) { $0 + Int128($1.reservedCents) }
            guard totalReserved <= Int128(moneyLimit) else {
                throw LedgerError.invalid("Total reserved amount in this savings goal exceeds the supported limit.")
            }
            try next.ensureReservesBacked(for: [accountID])
        case .closeRelease, .closeConsolidate:
            throw LedgerError.invalid("Close events cannot be undone.")
        }
        next.retiredIDs.insert(eventID)
        next.savingsGoals[goalIndex].revision = UUID()
        self = next
    }

    package mutating func closeSavingsGoalToRespectiveAccounts(
        id: UUID,
        status: GoalStatus? = nil,
        date: Date = .now
    ) throws {
        var next = self
        guard let goalIndex = next.savingsGoals.firstIndex(where: { $0.id == id }) else {
            throw LedgerError.invalid("This savings goal no longer exists.")
        }
        guard next.savingsGoals[goalIndex].status == .active else {
            throw LedgerError.invalid("This savings goal is already closed.")
        }
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid date.")
        }
        let resolvedStatus: GoalStatus
        if let status {
            guard status != .active else { throw LedgerError.invalid("Choose a closed status.") }
            resolvedStatus = status
        } else {
            resolvedStatus = next.savingsGoals[goalIndex].isGoalReached ? .completed : .cancelled
        }
        let released = next.savingsGoals[goalIndex].allocations
        let saved = next.savingsGoals[goalIndex].savedCents
        let summary: String
        if released.isEmpty {
            summary = "Closed with no reserved funds"
        } else if released.count == 1 {
            let name = next.accounts.first(where: { $0.id == released[0].accountID })?.name ?? "account"
            summary = "Released to \(name)"
        } else {
            summary = "Released to \(released.count) accounts"
        }
        let effectiveDate = Self.effectiveReleaseDate(date, after: next.savingsGoals[goalIndex].events)
        next.savingsGoals[goalIndex].finalSavedCents = saved
        next.savingsGoals[goalIndex].allocations = []
        next.savingsGoals[goalIndex].status = resolvedStatus
        next.savingsGoals[goalIndex].closedAt = effectiveDate
        next.savingsGoals[goalIndex].closedSummary = summary
        next.savingsGoals[goalIndex].events.append(
            GoalEvent(kind: .closeRelease, accountID: nil, amount: saved, date: effectiveDate, note: summary, releasedAllocations: released)
        )
        next.savingsGoals[goalIndex].revision = UUID()
        self = next
    }

    @discardableResult
    package mutating func closeSavingsGoalToSingleAccount(
        id: UUID,
        destinationAccountID: UUID,
        status: GoalStatus? = nil,
        date: Date = .now
    ) throws -> [Purchase] {
        var next = self
        guard let goalIndex = next.savingsGoals.firstIndex(where: { $0.id == id }) else {
            throw LedgerError.invalid("This savings goal no longer exists.")
        }
        guard next.savingsGoals[goalIndex].status == .active else {
            throw LedgerError.invalid("This savings goal is already closed.")
        }
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid date.")
        }
        let goalCurrency = next.savingsGoals[goalIndex].currencyCode
        guard let destination = next.accounts.first(where: {
            $0.id == destinationAccountID && !$0.isDeleted && !$0.isArchived && $0.currencyCode == goalCurrency
        }) else {
            throw LedgerError.invalid("Choose an active destination account in \(goalCurrency).")
        }
        let resolvedStatus: GoalStatus
        if let status {
            guard status != .active else { throw LedgerError.invalid("Choose a closed status.") }
            resolvedStatus = status
        } else {
            resolvedStatus = next.savingsGoals[goalIndex].isGoalReached ? .completed : .cancelled
        }
        let released = next.savingsGoals[goalIndex].allocations
        let saved = next.savingsGoals[goalIndex].savedCents
        let goalName = next.savingsGoals[goalIndex].name
        let transferCategory = next.categories.first(where: { $0.kind == .transfer })?.name ?? "Transfer"

        // Unlock allocations before recording transfers so this goal's own reserves don't block the transfers.
        next.savingsGoals[goalIndex].allocations = []
        var createdTransfers: [Purchase] = []
        for allocation in released where allocation.accountID != destinationAccountID {
            let transfer = Purchase(
                kind: .transfer,
                title: "Goal release: \(goalName)",
                category: transferCategory,
                accountID: allocation.accountID,
                destinationAccountID: destinationAccountID,
                total: allocation.reservedCents,
                date: date,
                createdAt: .now,
                updatedAt: .now
            )
            next.purchases.append(transfer)
            createdTransfers.append(transfer)
        }

        let effectiveDate = Self.effectiveReleaseDate(date, after: next.savingsGoals[goalIndex].events)
        let summary = released.isEmpty ? "Closed with no reserved funds" : "Released to \(destination.name)"
        next.savingsGoals[goalIndex].finalSavedCents = saved
        next.savingsGoals[goalIndex].status = resolvedStatus
        next.savingsGoals[goalIndex].closedAt = effectiveDate
        next.savingsGoals[goalIndex].closedSummary = summary
        next.savingsGoals[goalIndex].events.append(
            GoalEvent(
                kind: .closeConsolidate,
                accountID: destinationAccountID,
                amount: saved,
                date: effectiveDate,
                note: summary,
                releasedAllocations: released
            )
        )
        next.savingsGoals[goalIndex].revision = UUID()
        try next.ensureReservesBacked(for: released.map(\.accountID) + [destinationAccountID])
        self = next
        return createdTransfers
    }

    package mutating func releaseReservesAndSavePurchase(
        _ purchase: Purchase,
        releases: [(goalID: UUID, accountID: UUID, amount: Int64)],
        date: Date = .now
    ) throws {
        var next = self
        let label = purchase.title.trimmed.isEmpty ? purchase.category.trimmed : purchase.title.trimmed
        let note = label.isEmpty ? "Released for transaction" : "Released for \(label)"
        for release in releases where release.amount > 0 {
            let existingEvents = next.savingsGoals.first(where: { $0.id == release.goalID })?.events ?? []
            let releaseDate = Self.effectiveReleaseDate(date, after: existingEvents, accountID: release.accountID)
            try next.withdrawFromSavingsGoal(
                goalID: release.goalID,
                accountID: release.accountID,
                amount: release.amount,
                date: releaseDate,
                note: note
            )
        }
        try next.save(purchase)
        self = next
    }

    package mutating func releaseReservesAndSavePurchase(
        _ purchase: Purchase,
        accountID: UUID,
        releases: [(goalID: UUID, amount: Int64)],
        date: Date = .now
    ) throws {
        try releaseReservesAndSavePurchase(
            purchase,
            releases: releases.map { (goalID: $0.goalID, accountID: accountID, amount: $0.amount) },
            date: date
        )
    }

    @discardableResult
    package mutating func releaseReservesAndPostDueOccurrence(
        scheduleID: UUID,
        occurrenceDate: Date,
        overrideAmount: Int64? = nil,
        overrideDestinationAmount: Int64? = nil,
        overrideDate: Date? = nil,
        releases: [(goalID: UUID, accountID: UUID, amount: Int64)],
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> Purchase {
        var next = self
        let title = next.schedules.first(where: { $0.id == scheduleID })?.title.trimmed ?? "scheduled transaction"
        let note = "Released for \(title)"
        for release in releases where release.amount > 0 {
            let existingEvents = next.savingsGoals.first(where: { $0.id == release.goalID })?.events ?? []
            let releaseDate = Self.effectiveReleaseDate(date, after: existingEvents, accountID: release.accountID)
            try next.withdrawFromSavingsGoal(
                goalID: release.goalID,
                accountID: release.accountID,
                amount: release.amount,
                date: releaseDate,
                note: note
            )
        }
        let purchase = try next.postDueOccurrence(
            scheduleID: scheduleID,
            occurrenceDate: occurrenceDate,
            overrideAmount: overrideAmount,
            overrideDestinationAmount: overrideDestinationAmount,
            overrideDate: overrideDate,
            calendar: calendar
        )
        self = next
        return purchase
    }
}

public enum TransferAccountingEffect: Sendable, Equatable {
    case neutral
    case expense(category: String, baseAmount: Int64)
    case income(baseAmount: Int64)
}

public extension Ledger {
    func transferAccountingEffect(for purchase: Purchase, calendar: Calendar = .current) -> TransferAccountingEffect {
        guard purchase.kind == .transfer,
              let destID = purchase.destinationAccountID,
              let source = accounts.first(where: { $0.id == purchase.accountID }),
              let destination = accounts.first(where: { $0.id == destID }) else {
            return .neutral
        }
        let sourceFlag = source.kind.supportsTransferAsExpense && source.countTransfersAsExpense
        let destFlag = destination.kind.supportsTransferAsExpense && destination.countTransfersAsExpense
        if !sourceFlag && destFlag {
            if historicalFXMode == .transactionDate,
               destination.currencyCode == currencyCode,
               let destTotal = purchase.destinationTotal {
                return .expense(category: destination.effectiveTransferExpenseCategory, baseAmount: destTotal)
            }
            let baseAmount = convert(purchase.total, from: source.currencyCode, to: currencyCode, on: purchase.date, calendar: calendar)
            return .expense(category: destination.effectiveTransferExpenseCategory, baseAmount: baseAmount)
        }
        if sourceFlag && !destFlag {
            if historicalFXMode == .transactionDate,
               source.currencyCode == currencyCode {
                return .income(baseAmount: purchase.total)
            }
            let credited = purchase.destinationTotal ?? purchase.total
            let baseAmount = convert(credited, from: destination.currencyCode, to: currencyCode, on: purchase.date, calendar: calendar)
            return .income(baseAmount: baseAmount)
        }
        return .neutral
    }

    func heldInstallmentAmount(for accountID: UUID) -> Int64 {
        var total: Int128 = 0
        for schedule in schedules where schedule.isActive && schedule.scheduleType == .installment && schedule.kind == .expense && schedule.accountID == accountID {
            if let remaining = schedule.remainingInstallments, remaining > 0 {
                total += Int128(remaining) * Int128(schedule.amount)
            }
        }
        return Int64(clamping: total)
    }

    func totalHeldInstallmentsInBaseCurrency() -> Int64 {
        var total: Int128 = 0
        for account in visibleAccounts where !account.isArchived && account.kind == .creditCard && account.includeInTotals {
            let held = heldInstallmentAmount(for: account.id)
            if held > 0 {
                total += Int128(convert(held, from: account.currencyCode, to: currencyCode))
            }
        }
        return Int64(clamping: total)
    }

    func creditCardStatus(
        for accountID: UUID,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> CreditCardStatus? {
        guard let account = accounts.first(where: { $0.id == accountID }),
              account.kind == .creditCard else {
            return nil
        }
        return CreditCardCalculator.status(
            account: account,
            balanceCents: cashFlowBalance(for: accountID),
            heldInstallmentsCents: heldInstallmentAmount(for: accountID),
            asOf: now,
            calendar: calendar
        )
    }

    func loanSummary(
        for accountID: UUID,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> LoanSummary? {
        guard let account = accounts.first(where: { $0.id == accountID }),
              account.kind == .loan else {
            return nil
        }
        let config = account.loanConfig ?? LoanConfig(interestMethod: .simple)
        let accrual = loanAccrualState(for: accountID, asOf: now, calendar: calendar)
        let effectiveBalance: Int64
        if let accrual {
            let interest = Int128(accrual.totalCapitalizedInterestCents) + Int128(accrual.unbilledInterestCents)
            effectiveBalance = Int64(clamping: Int128(cashFlowBalance(for: accountID)) - interest)
        } else {
            effectiveBalance = cashFlowBalance(for: accountID)
        }
        return LoanCalculator.calculate(
            config: config,
            currentBalanceCents: effectiveBalance,
            accrualState: accrual,
            asOf: now,
            calendar: calendar
        )
    }

    /// Auto-interest accrual replay for a loan account, or `nil` when accrual is off or not configured.
    func loanAccrualState(
        for accountID: UUID,
        asOf now: Date = .now,
        calendar: Calendar = .current
    ) -> LoanAccrualState? {
        guard let account = accounts.first(where: { $0.id == accountID }),
              account.kind == .loan,
              let config = account.loanConfig,
              config.interestAccrual != .off else {
            return nil
        }
        return LoanCalculator.accrualState(
            config: config,
            openingBalanceCents: account.openingBalance,
            cashFlows: cashFlows(for: accountID),
            asOf: now,
            calendar: calendar
        )
    }
}
