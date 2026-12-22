import Foundation

public enum HistoricalFXMode: String, Codable, Sendable, CaseIterable {
    case transactionDate
    case currentRate
}

public struct ExchangeRateSnapshot: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        case auto
        case manual
        case seeded
    }

    public let day: String // "YYYY-MM-DD" (Gregorian)
    public var unitsPerUSD: [String: Double]
    /// Raw market `unitsPerUSD` for any currencies that were pinned during an `.auto` sync,
    /// so resetting a pinned currency can immediately restore the latest synced market rate.
    public var marketUnitsPerUSD: [String: Double]?
    public var source: Source

    public init(day: String, unitsPerUSD: [String: Double], marketUnitsPerUSD: [String: Double]? = nil, source: Source) {
        self.day = day
        self.unitsPerUSD = unitsPerUSD
        self.marketUnitsPerUSD = marketUnitsPerUSD
        self.source = source
    }

    public static func isValidDayKey(_ day: String) -> Bool {
        guard day.count == 10 else { return false }
        let parts = day.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), (1900...2200).contains(year),
              let month = Int(parts[1]), (1...12).contains(month),
              let dayNum = Int(parts[2]), (1...31).contains(dayNum) else {
            return false
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = cal.date(from: DateComponents(year: year, month: month, day: dayNum)) else { return false }
        let check = cal.dateComponents([.year, .month, .day], from: date)
        return check.year == year && check.month == month && check.day == dayNum
    }

    public func sanitized(supportedCurrencies: [String]) -> ExchangeRateSnapshot? {
        guard Self.isValidDayKey(day) else { return nil }
        let supported = Set(supportedCurrencies)
        var clean: [String: Double] = ["USD": 1.0]
        for (code, rate) in unitsPerUSD where code != "USD" && supported.contains(code) {
            if rate.isFinite, rate > 0 {
                clean[code] = rate
            }
        }
        var cleanMarket: [String: Double]?
        if let rawMarket = marketUnitsPerUSD {
            var filtered: [String: Double] = [:]
            for (code, rate) in rawMarket where supported.contains(code) && rate.isFinite && rate > 0 {
                filtered[code] = rate
            }
            if !filtered.isEmpty { cleanMarket = filtered }
        }
        return ExchangeRateSnapshot(day: day, unitsPerUSD: clean, marketUnitsPerUSD: cleanMarket, source: source)
    }

    public static func normalize(_ snapshots: [ExchangeRateSnapshot], supportedCurrencies: [String]) -> [ExchangeRateSnapshot] {
        var byDay: [String: ExchangeRateSnapshot] = [:]
        for raw in snapshots {
            guard let clean = raw.sanitized(supportedCurrencies: supportedCurrencies) else { continue }
            byDay[clean.day] = clean
        }
        return byDay.values.sorted { $0.day < $1.day }
    }
}
