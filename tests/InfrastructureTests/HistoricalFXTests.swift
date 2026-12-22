import Application
import Domain
import Foundation
import Infrastructure
import Testing

private final class FXMemoryStore: PurchaseStore {
    var ledger: Ledger
    init(_ ledger: Ledger = Ledger()) { self.ledger = ledger }
    func load() throws -> Ledger { ledger }
    func save(_ ledger: Ledger) throws { self.ledger = ledger }
}

@Suite("V6-T02 — Dated USD-anchored FX history, pinned overrides & cross-query parity")
struct HistoricalFXTests {
    private static func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private static func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utcCalendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test("Daily USD-anchored snapshots convert accurately across dates and survive switching to a 3rd base currency")
    func usdAnchoredSnapshotsSurviveThirdCurrencySwitch() throws {
        let cal = Self.utcCalendar()
        let dec1 = Self.utcDate(2026, 12, 1)
        let dec2 = Self.utcDate(2026, 12, 2)
        let sgdAcc = Account(name: "SGD Bank", kind: .bank, openingBalance: 100_000, currencyCode: "SGD")
        let lunch = Purchase(title: "Lunch", category: "Food", accountID: sgdAcc.id, total: 1_000, date: dec1)
        let dinner = Purchase(title: "Dinner", category: "Food", accountID: sgdAcc.id, total: 1_000, date: dec2)

        let snap1 = ExchangeRateSnapshot(
            day: "2026-12-01",
            unitsPerUSD: ["USD": 1.0, "MYR": 4.02, "SGD": 1.34, "EUR": 0.92],
            source: .auto
        )
        let snap2 = ExchangeRateSnapshot(
            day: "2026-12-02",
            unitsPerUSD: ["USD": 1.0, "MYR": 5.36, "SGD": 1.34, "EUR": 0.91],
            source: .auto
        )

        let session = try LedgerSession(store: FXMemoryStore(
            Ledger(
                accounts: [sgdAcc],
                purchases: [lunch, dinner],
                currencyCode: "MYR",
                exchangeRates: ["SGD": 4.0],
                exchangeRateHistory: [snap2, snap1] // intentionally unsorted to test normalization
            )
        ))

        // Normalized ascending order.
        #expect(session.ledger.exchangeRateHistory.map(\.day) == ["2026-12-01", "2026-12-02"])

        // 1 Dec lunch = 10 SGD * (4.02/1.34) = RM 30.00; 2 Dec dinner = 10 SGD * (5.36/1.34) = RM 40.00.
        #expect(session.ledger.convert(1_000, from: "SGD", to: "MYR", on: dec1, calendar: cal) == 3_000)
        #expect(session.ledger.convert(1_000, from: "SGD", to: "MYR", on: dec2, calendar: cal) == 4_000)

        let summary = session.ledger.summary(in: dec1, calendar: cal)
        #expect(summary.spent == 7_000)
        let breakdown = session.ledger.categoryBreakdown(in: dec1, calendar: cal)
        #expect(breakdown.first?.spent == 7_000)

        // Flip to Current rate -> both lunches revalue at live 1:4 = RM 40 each (RM 80 total).
        try session.setHistoricalFXMode(.currentRate)
        #expect(session.ledger.summary(in: dec1, calendar: cal).spent == 8_000)
        #expect(session.ledger.categoryBreakdown(in: dec1, calendar: cal).first?.spent == 8_000)

        // Flip back to Transaction date rate -> RM 70 restored without mutating purchases.
        try session.setHistoricalFXMode(.transactionDate)
        #expect(session.ledger.summary(in: dec1, calendar: cal).spent == 7_000)

        // Switch main currency to USD -> 10 SGD on 1 Dec = 10 * (1.0/1.34) = $7.46 (746 cents).
        try session.changeCurrency("USD")
        #expect(session.ledger.convert(1_000, from: "SGD", to: "USD", on: dec1, calendar: cal) == 746)
        // Switch main currency to EUR -> 10 SGD on 1 Dec = 10 * (0.92/1.34) = €6.87 (687 cents).
        try session.changeCurrency("EUR")
        #expect(session.ledger.convert(1_000, from: "SGD", to: "EUR", on: dec1, calendar: cal) == 687)
    }

    @Test("Direct merchant-currency rule preserves originalTotal and scales partial splits accurately in transactionDate mode")
    func originalCurrencyDirectRuleAndPartialScaling() throws {
        let cal = Self.utcCalendar()
        let jan10 = Self.utcDate(2026, 1, 10)
        let myrCard = Account(name: "MYR Card", kind: .creditCard, currencyCode: "MYR")
        let friend = Share(name: "Sam", amount: 2_300) // half of RM 46.00
        let meal = Purchase(
            title: "US Subscription",
            category: "Bills",
            accountID: myrCard.id,
            total: 4_600,
            date: jan10,
            shares: [friend],
            originalCurrency: "USD",
            originalTotal: 1_000,
            exchangeRate: 4.60
        )
        let snap = ExchangeRateSnapshot(
            day: "2026-01-10",
            unitsPerUSD: ["USD": 1.0, "MYR": 4.52], // mid-market without bank FX fee
            source: .auto
        )
        let session = try LedgerSession(store: FXMemoryStore(
            Ledger(
                accounts: [myrCard],
                purchases: [meal],
                currencyCode: "USD",
                exchangeRates: ["MYR": 0.20], // live 1 USD = 5.00 MYR
                exchangeRateHistory: [snap]
            )
        ))

        // Full amount stays exact $10.00 (1000 cents), NOT $10.18 (snapshot) or $9.20 (live).
        #expect(session.ledger.summary(in: jan10, calendar: cal).paid == 1_000)
        #expect(session.ledger.summary(in: jan10, calendar: cal).spent == 1_000)

        // After Sam repays half (RM 23.00), netCost is RM 23.00 -> scales cleanly to $5.00 (500 cents).
        try session.record(Repayment(shareID: friend.id, accountID: myrCard.id, amount: 2_300, date: jan10), for: meal.id)
        #expect(session.ledger.summary(in: jan10, calendar: cal).spent == 500)
        #expect(session.ledger.categoryBreakdown(in: jan10, calendar: cal).first?.spent == 500)

        // In currentRate mode, RM 23.00 converts at live 0.20 = $4.60 (460 cents).
        try session.setHistoricalFXMode(.currentRate)
        #expect(session.ledger.summary(in: jan10, calendar: cal).spent == 460)
    }

    @Test("Pinned custom rates survive FX sync in both live rates and snapshots, and reset restores synced rate")
    func pinnedCustomRatesAndResetBehavior() throws {
        let cal = Self.utcCalendar()
        let day1 = Self.utcDate(2026, 12, 20)
        let bank = Account(name: "MYR", kind: .bank, currencyCode: "MYR")
        let session = try LedgerSession(store: FXMemoryStore(Ledger(accounts: [bank], currencyCode: "MYR")))

        // User pins SGD = 3.38 manually.
        try session.setExchangeRate(3.38, for: "SGD", now: day1, calendar: cal)
        #expect(session.ledger.pinnedExchangeRateCurrencies.contains("SGD"))
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR") - 3.38) < 1e-9)

        // Frankfurter sync arrives on 2026-12-21 with SGD=1.30, EUR=0.92, MYR=4.20 (market SGD->MYR = 3.2307).
        let day2 = Self.utcDate(2026, 12, 21)
        try session.applyFXSyncSnapshot(ExchangeRateSnapshot(
            day: "2026-12-21",
            unitsPerUSD: ["USD": 1.0, "MYR": 4.20, "SGD": 1.30, "EUR": 0.92],
            source: .auto
        ), now: day2, calendar: cal)

        // Pinned SGD stays 3.38 in BOTH live rate AND the 2026-12-21 snapshot; unpinned EUR updates to 4.20/0.92.
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR") - 3.38) < 1e-6)
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR", on: day2, calendar: cal) - 3.38) < 1e-6)
        #expect(abs(session.ledger.rate(from: "EUR", to: "MYR") - (4.20 / 0.92)) < 1e-6)

        // Resetting SGD unpins it and restores the latest synced market rate (4.20/1.30) in both live & today's snapshot.
        try session.resetExchangeRate(for: "SGD", now: day2, calendar: cal)
        #expect(!session.ledger.pinnedExchangeRateCurrencies.contains("SGD"))
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR") - (4.20 / 1.30)) < 1e-6)
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR", on: day2, calendar: cal) - (4.20 / 1.30)) < 1e-6)
    }

    @Test("v2 migration pins existing custom rates and seeds upgradeDay-1 snapshot preserving pre-upgrade totals")
    func v2MigrationPinsCustomRatesAndSeedsBaselineSnapshot() throws {
        let cal = Self.utcCalendar()
        let upgradeDay = Self.utcDate(2026, 12, 22)
        let sgdAcc = Account(name: "SGD", kind: .bank, openingBalance: 10_000, currencyCode: "SGD")
        let oldSpend = Purchase(title: "Old Meal", category: "Food", accountID: sgdAcc.id, total: 1_000, date: Self.utcDate(2026, 11, 10))
        let legacyLedger = Ledger(
            accounts: [sgdAcc],
            purchases: [oldSpend],
            currencyCode: "MYR",
            exchangeRates: ["SGD": 3.30]
        )
        struct V2Doc: Encodable { let version: Int; let ledger: Ledger }
        let v2Bytes = try JSONEncoder().encode(V2Doc(version: 2, ledger: legacyLedger))

        let decoded = try LocalPurchaseStore.decodeDocument(v2Bytes, upgradeDate: upgradeDay)
        #expect(decoded.version == 2)
        #expect(decoded.ledger.pinnedExchangeRateCurrencies == ["SGD"])
        #expect(decoded.ledger.exchangeRateHistory.count == 1)
        #expect(decoded.ledger.exchangeRateHistory[0].source == .seeded)
        #expect(decoded.ledger.summary(in: Self.utcDate(2026, 11, 10), calendar: cal).spent == 3_300)

        // Even after unpinning SGD and syncing a new rate on Dec 22, Nov 10 stays locked at RM 33.00.
        let session = try LedgerSession(store: FXMemoryStore(decoded.ledger))
        try session.resetExchangeRate(for: "SGD", now: upgradeDay, calendar: cal)
        try session.applyFXSyncSnapshot(ExchangeRateSnapshot(
            day: "2026-12-22",
            unitsPerUSD: ["USD": 1.0, "MYR": 4.50, "SGD": 1.25], // 3.60 MYR/SGD
            source: .auto
        ), now: upgradeDay, calendar: cal)
        #expect(session.ledger.summary(in: Self.utcDate(2026, 11, 10), calendar: cal).spent == 3_300)
    }

    @Test("Home summary, Insights breakdown, Budgets and Cash Flow agree cent-for-cent under both FX modes")
    func crossQueryParityUnderBothFXModes() throws {
        let cal = Self.utcCalendar()
        let dec1 = Self.utcDate(2026, 12, 1)
        let sgdAcc = Account(name: "SGD", kind: .bank, openingBalance: 100_000, currencyCode: "SGD")
        let expense = Purchase(title: "Groceries", category: "Food", accountID: sgdAcc.id, total: 2_500, date: dec1)
        let budget = Budget(category: "Food", limit: 20_000)
        let snap = ExchangeRateSnapshot(day: "2026-12-01", unitsPerUSD: ["USD": 1.0, "MYR": 4.02, "SGD": 1.34], source: .auto)

        let session = try LedgerSession(store: FXMemoryStore(
            Ledger(
                accounts: [sgdAcc],
                purchases: [expense],
                currencyCode: "MYR",
                exchangeRates: ["SGD": 3.50],
                exchangeRateHistory: [snap],
                budgets: [budget]
            )
        ))

        for mode in [HistoricalFXMode.transactionDate, .currentRate] {
            try session.setHistoricalFXMode(mode)
            let expected: Int64 = mode == .transactionDate ? 7_500 : 8_750
            let insights = session.ledger.monthlyInsights(in: dec1, asOf: dec1, calendar: cal)
            let trend = session.ledger.cashFlowTrend(endingIn: dec1, months: 1, calendar: cal)
            let search = session.ledger.searchTransactions(TransactionFilter(minAmount: expected, maxAmount: expected), calendar: cal)
            #expect(insights.summary.spent == expected)
            #expect(insights.categories.first?.spent == expected)
            #expect(insights.budgets.first?.spent == expected)
            #expect(trend.first?.spent == expected)
            #expect(search.purchases.count == 1)
            #expect(search.totalSpent == expected)
        }
    }

    @Test("P0-1: Weekend Frankfurter sync clamps to today and never overwrites pre-upgrade seeded baseline")
    func weekendSyncClampsToTodayAndPreservesSeededBaseline() throws {
        let cal = Self.utcCalendar()
        let sunday = Self.utcDate(2026, 12, 20)
        let nov10 = Self.utcDate(2026, 11, 10)
        let sgdAcc = Account(name: "SGD", kind: .bank, openingBalance: 10_000, currencyCode: "SGD")
        let oldSpend = Purchase(title: "Old", category: "Food", accountID: sgdAcc.id, total: 1_000, date: nov10)
        let todaySpend = Purchase(title: "Today", category: "Food", accountID: sgdAcc.id, total: 1_000, date: sunday)
        let legacy = Ledger(accounts: [sgdAcc], purchases: [oldSpend, todaySpend], currencyCode: "MYR", exchangeRates: ["SGD": 3.30])
        struct V2Doc: Encodable { let version: Int; let ledger: Ledger }
        let decoded = try LocalPurchaseStore.decodeDocument(JSONEncoder().encode(V2Doc(version: 2, ledger: legacy)), upgradeDate: sunday)

        let session = try LedgerSession(store: FXMemoryStore(decoded.ledger))
        try session.resetExchangeRate(for: "SGD", now: sunday, calendar: cal)
        // Frankfurter returns Friday 2026-12-18 while user upgrades & syncs on Sunday 2026-12-20 (seeded is Sat 2026-12-19).
        try session.applyFXSyncSnapshot(ExchangeRateSnapshot(
            day: "2026-12-18",
            unitsPerUSD: ["USD": 1.0, "MYR": 4.50, "SGD": 1.25], // 3.60 MYR/SGD
            source: .auto
        ), now: sunday, calendar: cal)

        // Pre-upgrade Nov 10 remains on Saturday's .seeded baseline (3.30 -> RM 33.00).
        #expect(session.ledger.summary(in: nov10, calendar: cal).spent == 3_300)
        // Sunday transaction uses Sunday's clamped .auto sync (3.60 -> RM 36.00).
        #expect(session.ledger.summary(in: sunday, calendar: cal).spent == 3_600)
        #expect(session.ledger.exchangeRateHistory.last?.day == "2026-12-20")
    }

    @Test("P0-2 & P0-3: Pinning USD on MYR base preserves unpinned cross-rates; same-day manual edit & reset keep market rates intact")
    func pinningUSDOnNonUSDBaseAndSameDayResetPreservesAccuracy() throws {
        let cal = Self.utcCalendar()
        let day = Self.utcDate(2026, 12, 21)
        let bank = Account(name: "MYR", kind: .bank, currencyCode: "MYR")
        let session = try LedgerSession(store: FXMemoryStore(Ledger(accounts: [bank], currencyCode: "MYR")))

        // Auto sync arrives: 1 USD = 4.20 MYR, 1.30 SGD (3.23077 MYR), 0.92 EUR (4.56522 MYR).
        try session.applyFXSyncSnapshot(ExchangeRateSnapshot(
            day: "2026-12-21",
            unitsPerUSD: ["USD": 1.0, "MYR": 4.20, "SGD": 1.30, "EUR": 0.92],
            source: .auto
        ), now: day, calendar: cal)

        // User pins USD = 5.00 MYR on the same day.
        try session.setExchangeRate(5.00, for: "USD", now: day, calendar: cal)
        #expect(abs(session.ledger.rate(from: "USD", to: "MYR", on: day, calendar: cal) - 5.00) < 1e-6)
        // Unpinned SGD -> MYR and EUR -> MYR in today's snapshot MUST match live market rates (not inflate by 5.0/4.2)!
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR", on: day, calendar: cal) - (4.20 / 1.30)) < 1e-6)
        #expect(abs(session.ledger.rate(from: "EUR", to: "MYR", on: day, calendar: cal) - (4.20 / 0.92)) < 1e-6)

        // Resetting USD on the same day restores live market 4.20 in BOTH live rates and today's snapshot!
        try session.resetExchangeRate(for: "USD", now: day, calendar: cal)
        #expect(!session.ledger.pinnedExchangeRateCurrencies.contains("USD"))
        #expect(abs(session.ledger.rate(from: "USD", to: "MYR") - 4.20) < 1e-6)
        #expect(abs(session.ledger.rate(from: "USD", to: "MYR", on: day, calendar: cal) - 4.20) < 1e-6)

        // Mistyped SGD = 35.0 then immediately reset -> today's snapshot clears 35.0 back to 4.20/1.30.
        try session.setExchangeRate(35.0, for: "SGD", now: day, calendar: cal)
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR", on: day, calendar: cal) - 35.0) < 1e-6)
        try session.resetExchangeRate(for: "SGD", now: day, calendar: cal)
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR", on: day, calendar: cal) - (4.20 / 1.30)) < 1e-6)
    }

    @Test("P2-2: Cross-currency transferAccountingEffect uses exact base destinationTotal and convert preserves negative sign")
    func crossCurrencyTransferEffectAndNegativeConvertSign() throws {
        let cal = Self.utcCalendar()
        let dec1 = Self.utcDate(2026, 12, 1)
        let usdBank = Account(name: "USD Bank", kind: .bank, openingBalance: 100_000, currencyCode: "USD")
        let myrSavings = Account(
            name: "MYR Goal",
            kind: .savings,
            currencyCode: "MYR",
            countTransfersAsExpense: true,
            transferExpenseCategory: "Bills"
        )
        let transfer = Purchase(
            kind: .transfer,
            title: "Save MYR",
            category: "Transfer",
            accountID: usdBank.id,
            destinationAccountID: myrSavings.id,
            total: 10_000, // $100 USD
            date: dec1,
            destinationTotal: 45_200 // bank credited RM 452.00
        )
        let snap = ExchangeRateSnapshot(day: "2026-12-01", unitsPerUSD: ["USD": 1.0, "MYR": 4.45], source: .auto)
        let ledger = Ledger(
            accounts: [usdBank, myrSavings],
            purchases: [transfer],
            currencyCode: "MYR",
            exchangeRateHistory: [snap]
        )
        // Uses exact RM 452.00 destinationTotal instead of mid-market RM 445.00 in transactionDate mode.
        #expect(ledger.summary(in: dec1, calendar: cal).spent == 45_200)
        // Negative cents with originalCurrency == target preserves sign.
        #expect(ledger.convert(-4_520, from: "MYR", to: "USD", on: dec1, originalCurrency: "USD", originalTotal: 1_000, calendar: cal) == -1_000)
    }
}
