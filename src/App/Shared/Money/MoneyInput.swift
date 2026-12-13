import Foundation

enum MoneyInput {
    static func parse(_ text: String, locale: Locale = .current) -> Int64? {
        let decimal = locale.decimalSeparator ?? "."
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: decimal, with: ".")
        let parts = input.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count <= 2, parts.contains(where: { !$0.isEmpty }) else { return nil }
        let fraction = parts.count == 2 ? parts[1] : ""
        guard fraction.count <= 2 else { return nil }
        let digits = parts[0] + fraction + String(repeating: "0", count: 2 - fraction.count)
        var cents: Int64 = 0
        for character in digits {
            guard let digit = character.wholeNumberValue, (0...9).contains(digit),
                  character.unicodeScalars.allSatisfy(CharacterSet.decimalDigits.contains),
                  cents <= (Int64.max - Int64(digit)) / 10 else { return nil }
            cents = cents * 10 + Int64(digit)
        }
        return cents
    }

    static func edit(_ cents: Int64, locale: Locale = .current) -> String {
        let amount = Decimal(cents) / 100
        return amount.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(2)))
    }

    static func display(_ cents: Int64, currency: String, locale: Locale = .current) -> String {
        (Decimal(cents) / 100).formatted(.currency(code: currency).locale(locale).precision(.fractionLength(2)))
    }
}
