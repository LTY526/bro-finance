import Foundation

struct FXConversion {
    private(set) var rate: Double
    private var original: Int64?
    private var credited: Int64?

    init(rate: Double, original: Int64? = nil, credited: Int64? = nil) {
        self.rate = rate
        self.original = original
        self.credited = credited
    }

    mutating func setConverted(_ cents: Int64, for source: Int64) {
        guard source > 0, cents >= 0 else { return }
        self = FXConversion(rate: Double(cents) / Double(source), original: source, credited: cents)
    }

    mutating func setRate(_ value: Double) {
        self = FXConversion(rate: value)
    }

    func converted(_ source: Int64) -> Int64? {
        guard source > 0, rate.isFinite, rate > 0 else { return nil }
        // Keep the exact posted credit when reopening a transaction with a rounded rate.
        if source == original, let credited { return credited }
        // Decimal(Double) can turn a half-cent such as 1.005 into 1.004999…
        guard let decimalRate = Decimal(string: String(rate), locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        var amount = Decimal(source) * decimalRate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 0, .plain)
        guard rounded > 0, rounded <= Decimal(CalculatorEngine.maxMoneyCents) else { return nil }
        return NSDecimalNumber(decimal: rounded).int64Value
    }
}

struct FXRateInput {
    private(set) var text: String?

    mutating func press(_ key: CalculatorEngine.Key, currentRate: Double) -> Double {
        var input = text ?? ""
        switch key {
        case .digit(let digit):
            append(String(digit), to: &input)
        case .doubleZero:
            append("00", to: &input)
        case .decimal:
            if !input.contains(".") { input = input.isEmpty ? "0." : input + "." }
        case .backspace:
            let initial = RateFormat.edit(currentRate, locale: Locale(identifier: "en_US_POSIX"))
            input = String((text ?? initial).dropLast())
        case .clear:
            input = ""
        case .op, .equals:
            return currentRate
        }
        text = input
        return Double(input) ?? 0
    }

    private func append(_ digits: String, to input: inout String) {
        for digit in digits {
            if let dot = input.firstIndex(of: ".") {
                guard input[dot...].count <= 6 else { return }
            } else if input.count >= 10 { return }
            input.append(digit)
        }
    }
}
