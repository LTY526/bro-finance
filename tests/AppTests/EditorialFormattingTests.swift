import CoreGraphics
import Domain
import Foundation
import Testing
@testable import BroFinance

@Test func heroSymbolCoversAllSupportedCurrenciesAndFallback() {
    let expected: [String: String] = [
        "MYR": "RM",
        "USD": "$",
        "SGD": "S$",
        "AUD": "A$",
        "CAD": "C$",
        "EUR": "€",
        "GBP": "£",
        "HKD": "HK$",
        "THB": "฿",
        "INR": "₹",
        "CNY": "¥",
        "NZD": "NZ$",
        "PHP": "₱",
        "JPY": "¥",
        "IDR": "Rp"
    ]

    #expect(Set(Ledger.supportedCurrencies) == Set(expected.keys))

    for code in Ledger.supportedCurrencies {
        let symbol = MoneyInput.heroSymbol(for: code)
        #expect(symbol == expected[code])
        #expect(MoneyInput.heroSymbol(for: code.lowercased()) == expected[code])
    }

    #expect(MoneyInput.heroSymbol(for: "chf") == "CHF")
    #expect(MoneyInput.heroSymbol(for: " krw ") == "KRW")
    #expect(MoneyInput.heroSymbol(for: "XYZ") == "XYZ")
    #expect(MoneyInput.heroSymbol(for: "") == "")
    #expect(MoneyInput.heroSymbol(for: "   ") == "")
}

@Test func symbolDisplayFormatsCurrenciesGroupingSignAndZero() {
    #expect(MoneyInput.symbolDisplay(4_000, currency: "MYR") == "RM 40.00")
    #expect(MoneyInput.symbolDisplay(2_500, currency: "USD") == "$25.00")
    #expect(MoneyInput.symbolDisplay(2_500, currency: "SGD") == "S$ 25.00")
    #expect(MoneyInput.symbolDisplay(2_500, currency: "EUR") == "€25.00")
    #expect(MoneyInput.symbolDisplay(2_500, currency: "GBP") == "£25.00")
    #expect(MoneyInput.symbolDisplay(-12_000, currency: "MYR") == "-RM 120.00")
    #expect(MoneyInput.symbolDisplay(-2_500, currency: "USD") == "-$25.00")
    #expect(MoneyInput.symbolDisplay(123_456_789, currency: "MYR") == "RM 1,234,567.89")
    #expect(MoneyInput.symbolDisplay(123_456_789, currency: "USD") == "$1,234,567.89")
    #expect(MoneyInput.symbolDisplay(0, currency: "MYR") == "RM 0.00")
    #expect(MoneyInput.symbolDisplay(0, currency: "USD") == "$0.00")
    #expect(MoneyInput.symbolDisplay(1_250, currency: "CHF") == "CHF 12.50")
    #expect(MoneyInput.symbolDisplay(Int64.min, currency: "USD").hasPrefix("-$"))
    #expect(MoneyInput.symbolDisplay(Int64.max, currency: "MYR").hasPrefix("RM "))
}

@Test func compactDisplayFormatsThousandsMillionsWholeFractionalAndNegative() {
    #expect(MoneyInput.compactDisplay(99_999, currency: "MYR") == "RM 999.99")
    #expect(MoneyInput.compactDisplay(250_000, currency: "MYR") == "RM 2.5k")
    #expect(MoneyInput.compactDisplay(999_999, currency: "MYR") == "RM 10.0k")
    #expect(MoneyInput.compactDisplay(100_000, currency: "USD") == "$1.0k")
    #expect(MoneyInput.compactDisplay(99_994_999, currency: "IDR") == "Rp 999.9k")
    #expect(MoneyInput.compactDisplay(99_995_000, currency: "IDR") == "Rp 1.0m")
    #expect(MoneyInput.compactDisplay(99_999_999, currency: "MYR") == "RM 1.0m")
    #expect(MoneyInput.compactDisplay(-99_999_999, currency: "MYR") == "-RM 1.0m")
    #expect(MoneyInput.compactDisplay(150_000_000, currency: "MYR") == "RM 1.5m")
    #expect(MoneyInput.compactDisplay(100_000_000, currency: "USD") == "$1.0m")
    #expect(MoneyInput.compactDisplay(4_000, currency: "MYR") == "RM 40")
    #expect(MoneyInput.compactDisplay(4_000, currency: "USD") == "$40")
    #expect(MoneyInput.compactDisplay(1_250, currency: "USD") == "$12.50")
    #expect(MoneyInput.compactDisplay(1_250, currency: "MYR") == "RM 12.50")
    #expect(MoneyInput.compactDisplay(50, currency: "EUR") == "€0.50")
    #expect(MoneyInput.compactDisplay(0, currency: "MYR") == "RM 0")
    #expect(MoneyInput.compactDisplay(0, currency: "USD") == "$0")
    #expect(MoneyInput.compactDisplay(-250_000, currency: "MYR") == "-RM 2.5k")
    #expect(MoneyInput.compactDisplay(-150_000_000, currency: "SGD") == "-S$ 1.5m")
    #expect(MoneyInput.compactDisplay(-4_000, currency: "MYR") == "-RM 40")
    #expect(MoneyInput.compactDisplay(-1_250, currency: "USD") == "-$12.50")
    #expect(MoneyInput.compactDisplay(Int64.min, currency: "USD").hasPrefix("-$"))
    #expect(MoneyInput.compactDisplay(Int64.max, currency: "MYR").hasPrefix("RM "))
}

@Test func editorialDateFormatUsesFixedCalendarLocaleAndTimeZone() throws {
    let timeZone = try #require(TimeZone(secondsFromGMT: 0))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let locale = Locale(identifier: "en_GB")

    let dec15 = try #require(
        calendar.date(from: DateComponents(timeZone: timeZone, year: 2026, month: 12, day: 15, hour: 12))
    )
    #expect(EditorialDateFormat.dayMonth(dec15, calendar: calendar, locale: locale, timeZone: timeZone) == "15 Dec")
    #expect(EditorialDateFormat.dayMonthYear(dec15, calendar: calendar, locale: locale, timeZone: timeZone) == "15 Dec 2026")

    let jan5 = try #require(
        calendar.date(from: DateComponents(timeZone: timeZone, year: 2026, month: 1, day: 5, hour: 9))
    )
    #expect(EditorialDateFormat.dayMonth(jan5, calendar: calendar, locale: locale, timeZone: timeZone) == "5 Jan")
    #expect(EditorialDateFormat.dayMonthYear(jan5, calendar: calendar, locale: locale, timeZone: timeZone) == "5 Jan 2026")

    let lateUtc = try #require(
        calendar.date(from: DateComponents(timeZone: timeZone, year: 2026, month: 12, day: 15, hour: 23, minute: 30))
    )
    let plusEight = try #require(TimeZone(secondsFromGMT: 8 * 3600))
    var klCalendar = Calendar(identifier: .gregorian)
    klCalendar.timeZone = plusEight
    #expect(EditorialDateFormat.dayMonth(lateUtc, calendar: klCalendar, locale: locale, timeZone: plusEight) == "16 Dec")
    #expect(EditorialDateFormat.dayMonthYear(lateUtc, calendar: klCalendar, locale: locale, timeZone: plusEight) == "16 Dec 2026")
    #expect(EditorialDateFormat.dayMonth(lateUtc, calendar: klCalendar, locale: locale) == "16 Dec")
    #expect(EditorialDateFormat.dayMonthYear(lateUtc, calendar: klCalendar, locale: locale) == "16 Dec 2026")
}

@Test func broLayoutMetricsConcentricRadiusClampsAcrossCardRadiusRange() {
    let range = StyleDebugStore.Ranges.cardCornerRadius
    let lower = Int(range.lowerBound)
    let upper = Int(range.upperBound)

    #expect(BroLayoutMetrics.outerCardPadding == 12)
    #expect(BroLayoutMetrics.headerHorizontalInset == 6)

    for radius in lower...upper {
        let cardRadius = CGFloat(radius)
        let inner = BroLayoutMetrics.innerCornerRadius(for: cardRadius)
        let expected = max(CGFloat(10), cardRadius - BroLayoutMetrics.outerCardPadding)
        #expect(inner == expected)
        #expect(inner >= 10)
        #expect(inner <= cardRadius)
    }

    #expect(BroLayoutMetrics.innerCornerRadius(for: CGFloat(StyleDebugStore.Defaults.cardCornerRadius)) == 12)
    #expect(BroLayoutMetrics.innerCornerRadius(for: CGFloat(range.lowerBound)) == 10)
    #expect(BroLayoutMetrics.innerCornerRadius(for: 22) == 10)
    #expect(BroLayoutMetrics.innerCornerRadius(for: 24) == 12)
    #expect(BroLayoutMetrics.innerCornerRadius(for: CGFloat(range.upperBound)) == 22)
    #expect(BroLayoutMetrics.innerCornerRadius(for: 0) == 10)
    #expect(BroLayoutMetrics.innerCornerRadius(for: -5) == 10)
}

@Test func transactionTraySequenceMatchesNativeOrder() {
    #expect(
        TransactionTrayField.sequence(for: .expense, locked: false)
            == [.date, .amount, .account, .category, .note]
    )
    #expect(
        TransactionTrayField.sequence(for: .income, locked: false)
            == [.date, .amount, .account, .category, .note]
    )
    #expect(
        TransactionTrayField.sequence(for: .transfer, locked: false)
            == [.date, .amount, .from, .to, .note]
    )
    #expect(
        TransactionTrayField.sequence(for: .expense, locked: true)
            == [.category, .note]
    )
    #expect(
        TransactionTrayField.sequence(for: .income, locked: true)
            == [.category, .note]
    )
    #expect(
        TransactionTrayField.sequence(for: .transfer, locked: true)
            == [.note]
    )
}

@Test func datedSectionGroupsItemsByCalendarDayPreservingOrder() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))

    let d1Morning = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9)))
    let d1Evening = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 21)))
    let d2Noon = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 12)))

    let items = [
        (name: "Dinner", date: d1Evening),
        (name: "Coffee", date: d1Morning),
        (name: "Groceries", date: d2Noon)
    ]
    let sections = DatedSection.group(items, date: { $0.date }, calendar: calendar)
    #expect(sections.count == 2)
    #expect(sections[0].items.map(\.name) == ["Dinner", "Coffee"])
    #expect(sections[1].items.map(\.name) == ["Groceries"])
}
