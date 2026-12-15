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

    static func heroSymbol(for currency: String) -> String {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        switch code {
        case "MYR": return "RM"
        case "USD": return "$"
        case "SGD": return "S$"
        case "AUD": return "A$"
        case "CAD": return "C$"
        case "NZD": return "NZ$"
        case "HKD": return "HK$"
        case "EUR": return "€"
        case "GBP": return "£"
        case "JPY", "CNY": return "¥"
        case "THB": return "฿"
        case "INR": return "₹"
        case "PHP": return "₱"
        case "IDR": return "Rp"
        default: return code
        }
    }

    static func symbolDisplay(_ cents: Int64, currency: String) -> String {
        let sign = cents < 0 ? "-" : ""
        let absAmount = Decimal(cents.magnitude) / 100
        let formatted = absAmount.formatted(
            .number
                .locale(Locale(identifier: "en_US"))
                .grouping(.automatic)
                .precision(.fractionLength(2))
        )
        let symbol = heroSymbol(for: currency)
        let separator = symbol.count > 1 ? " " : ""
        return "\(sign)\(symbol)\(separator)\(formatted)"
    }

    static func compactDisplay(_ cents: Int64, currency: String) -> String {
        let symbol = heroSymbol(for: currency)
        let separator = symbol.count > 1 ? " " : ""
        let sign = cents < 0 ? "-" : ""
        let absValue = Double(cents.magnitude) / 100.0
        let posix = Locale(identifier: "en_US_POSIX")
        if cents.magnitude >= 99_995_000 {
            return "\(sign)\(symbol)\(separator)\(String(format: "%.1fm", locale: posix, absValue / 1_000_000))"
        }
        if absValue >= 1_000 {
            return "\(sign)\(symbol)\(separator)\(String(format: "%.1fk", locale: posix, absValue / 1_000))"
        }
        if cents.magnitude % 100 == 0 {
            return "\(sign)\(symbol)\(separator)\(cents.magnitude / 100)"
        }
        return "\(sign)\(symbol)\(separator)\(String(format: "%.2f", locale: posix, absValue))"
    }
}
