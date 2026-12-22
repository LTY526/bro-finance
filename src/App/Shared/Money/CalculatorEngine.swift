import Foundation

struct CalculatorEngine: Sendable, Equatable {
    enum Operator: String, Sendable, Equatable, CaseIterable {
        case add = "+"
        case subtract = "-"
        case multiply = "×"
        case divide = "÷"

        var expectsScalarRHS: Bool {
            switch self {
            case .multiply, .divide: true
            case .add, .subtract: false
            }
        }
    }

    enum Key: Sendable, Equatable {
        case digit(Int)
        case doubleZero
        case decimal
        case op(Operator)
        case equals
        case backspace
        case clear
    }

    private enum Token: Sendable, Equatable {
        case money(Int64)
        case scalar(String)
        case op(Operator)
    }

    static let maxMoneyCents: Int64 = 1_000_000_000_000
    private static let maxScalarIntegerDigits = 10
    private static let maxScalarFractionDigits = 6

    let allowsZero: Bool
    private var tokens: [Token] = []
    private var replaceOnNextDigit = false

    init(initialCents: Int64? = nil, allowsZero: Bool = false) {
        self.allowsZero = allowsZero
        if let cents = initialCents, cents > 0 {
            tokens = [.money(min(cents, Self.maxMoneyCents))]
            replaceOnNextDigit = true
        }
    }

    var isEmpty: Bool {
        tokens.isEmpty
    }

    var hasOperator: Bool {
        tokens.contains {
            if case .op = $0 { return true }
            return false
        }
    }

    var trailingOperator: Operator? {
        if case .op(let op) = tokens.last { return op }
        return nil
    }

    var expectsScalarDecimal: Bool {
        switch tokens.last {
        case .scalar:
            return true
        case .op(let op) where op.expectsScalarRHS:
            return true
        default:
            return false
        }
    }

    var displayText: String {
        guard !tokens.isEmpty else { return "0.00" }
        return tokens.map { token in
            switch token {
            case .money(let cents): Self.formatCents(cents)
            case .scalar(let text): text
            case .op(let op): op.rawValue
            }
        }.joined(separator: " ")
    }

    var evaluatedCents: Int64? {
        evaluate(allowsZero: false)
    }

    var evaluatedCentsAllowingZero: Int64? {
        evaluate(allowsZero: true)
    }

    private func evaluate(allowsZero: Bool) -> Int64? {
        var active = tokens
        if case .op = active.last {
            active.removeLast()
        }
        if active.isEmpty {
            return allowsZero ? 0 : nil
        }

        var values: [Decimal] = []
        var operators: [Operator] = []

        for (index, token) in active.enumerated() {
            if index.isMultiple(of: 2) {
                switch token {
                case .money(let cents):
                    guard let decimal = Self.divide(Decimal(cents), Decimal(100)) else { return nil }
                    values.append(decimal)
                case .scalar(let raw):
                    guard let decimal = Self.parseDecimal(raw) else { return nil }
                    values.append(decimal)
                case .op:
                    return nil
                }
            } else {
                guard case .op(let op) = token else { return nil }
                operators.append(op)
            }
        }

        guard values.count == operators.count + 1 else { return nil }

        // First pass: multiplication and division left-to-right.
        var reducedValues: [Decimal] = [values[0]]
        var reducedOperators: [Operator] = []

        for index in operators.indices {
            let op = operators[index]
            let rhs = values[index + 1]
            switch op {
            case .multiply:
                guard let product = Self.multiply(reducedValues[reducedValues.count - 1], rhs) else { return nil }
                reducedValues[reducedValues.count - 1] = product
            case .divide:
                guard let quotient = Self.divide(reducedValues[reducedValues.count - 1], rhs) else { return nil }
                reducedValues[reducedValues.count - 1] = quotient
            case .add, .subtract:
                reducedOperators.append(op)
                reducedValues.append(rhs)
            }
        }

        // Second pass: addition and subtraction left-to-right.
        var total = reducedValues[0]
        for index in reducedOperators.indices {
            let op = reducedOperators[index]
            let rhs = reducedValues[index + 1]
            switch op {
            case .add:
                guard let sum = Self.add(total, rhs) else { return nil }
                total = sum
            case .subtract:
                guard let diff = Self.subtract(total, rhs) else { return nil }
                total = diff
            case .multiply, .divide:
                return nil
            }
        }

        guard let scaled = Self.multiply(total, Decimal(100)) else { return nil }
        var source = scaled
        var rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)

        let minCents: Int64 = allowsZero ? 0 : 1
        guard !rounded.isNaN,
              rounded >= Decimal(minCents),
              rounded <= Decimal(Self.maxMoneyCents),
              let cents = Int64(rounded.description),
              (minCents...Self.maxMoneyCents).contains(cents) else {
            return nil
        }
        return cents
    }

    mutating func press(_ key: Key) {
        switch key {
        case .digit(let digit):
            guard (0...9).contains(digit) else { return }
            appendDigit(digit)
        case .doubleZero:
            appendDoubleZero()
        case .decimal:
            appendDecimal()
        case .op(let op):
            appendOperator(op)
        case .equals:
            evaluateInPlace()
        case .backspace:
            deleteBackward()
        case .clear:
            tokens = []
            replaceOnNextDigit = false
        }
    }

    private mutating func appendDigit(_ digit: Int) {
        if replaceOnNextDigit {
            tokens = []
            replaceOnNextDigit = false
        }
        switch tokens.last {
        case nil:
            guard digit != 0 else { return }
            tokens.append(.money(Int64(digit)))
        case .money(let cents):
            let value = Int64(digit)
            guard cents <= (Self.maxMoneyCents - value) / 10 else { return }
            tokens[tokens.count - 1] = .money(cents * 10 + value)
        case .op(let op) where !op.expectsScalarRHS:
            guard digit != 0 else { return }
            tokens.append(.money(Int64(digit)))
        case .op:
            tokens.append(.scalar(String(digit)))
        case .scalar(var current):
            let char = String(digit)
            if let dotIndex = current.firstIndex(of: ".") {
                let fractionCount = current.distance(from: current.index(after: dotIndex), to: current.endIndex)
                guard fractionCount < Self.maxScalarFractionDigits else { return }
                current.append(char)
            } else if current == "0" {
                guard digit != 0 else { return }
                current = char
            } else {
                guard current.count < Self.maxScalarIntegerDigits else { return }
                current.append(char)
            }
            tokens[tokens.count - 1] = .scalar(current)
        }
    }

    private mutating func appendDoubleZero() {
        if replaceOnNextDigit {
            tokens = []
            replaceOnNextDigit = false
            return
        }
        switch tokens.last {
        case nil:
            return
        case .money(let cents):
            guard cents <= Self.maxMoneyCents / 100 else { return }
            tokens[tokens.count - 1] = .money(cents * 100)
        case .op(let op) where !op.expectsScalarRHS:
            return
        case .op:
            tokens.append(.scalar("0"))
        case .scalar(var current):
            if let dotIndex = current.firstIndex(of: ".") {
                let fractionCount = current.distance(from: current.index(after: dotIndex), to: current.endIndex)
                let zeros = min(2, max(0, Self.maxScalarFractionDigits - fractionCount))
                guard zeros > 0 else { return }
                current.append(String(repeating: "0", count: zeros))
            } else if current == "0" {
                return
            } else {
                let zeros = min(2, max(0, Self.maxScalarIntegerDigits - current.count))
                guard zeros > 0 else { return }
                current.append(String(repeating: "0", count: zeros))
            }
            tokens[tokens.count - 1] = .scalar(current)
        }
    }

    private mutating func appendDecimal() {
        switch tokens.last {
        case .scalar(var current):
            guard !current.contains(".") else { return }
            current.append(".")
            tokens[tokens.count - 1] = .scalar(current)
        case .op(let op) where op.expectsScalarRHS:
            tokens.append(.scalar("0."))
        case nil, .money, .op:
            return
        }
    }

    private mutating func appendOperator(_ op: Operator) {
        replaceOnNextDigit = false
        guard !tokens.isEmpty else { return }
        if case .op = tokens.last {
            tokens[tokens.count - 1] = .op(op)
        } else {
            tokens.append(.op(op))
        }
    }

    private mutating func evaluateInPlace() {
        guard let cents = evaluate(allowsZero: allowsZero) else { return }
        tokens = cents == 0 ? [] : [.money(cents)]
        replaceOnNextDigit = true
    }

    private mutating func deleteBackward() {
        replaceOnNextDigit = false
        guard let last = tokens.last else { return }
        switch last {
        case .op:
            tokens.removeLast()
        case .money(let cents):
            let shifted = cents / 10
            if shifted == 0 {
                tokens.removeLast()
            } else {
                tokens[tokens.count - 1] = .money(shifted)
            }
        case .scalar(var current):
            current.removeLast()
            if current.isEmpty {
                tokens.removeLast()
            } else {
                tokens[tokens.count - 1] = .scalar(current)
            }
        }
    }

    static func formatCents(_ cents: Int64) -> String {
        let whole = cents / 100
        let fraction = abs(cents % 100)
        return "\(whole).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    private static func parseDecimal(_ raw: String) -> Decimal? {
        let normalized = raw.hasSuffix(".") ? String(raw.dropLast()) : raw
        guard !normalized.isEmpty else { return nil }
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func add(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        var a = lhs
        var b = rhs
        var result = Decimal()
        let error = NSDecimalAdd(&result, &a, &b, .plain)
        return isFatal(error) ? nil : result
    }

    private static func subtract(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        var a = lhs
        var b = rhs
        var result = Decimal()
        let error = NSDecimalSubtract(&result, &a, &b, .plain)
        return isFatal(error) ? nil : result
    }

    private static func multiply(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        var a = lhs
        var b = rhs
        var result = Decimal()
        let error = NSDecimalMultiply(&result, &a, &b, .plain)
        return isFatal(error) ? nil : result
    }

    private static func divide(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        guard rhs != 0 else { return nil }
        var a = lhs
        var b = rhs
        var result = Decimal()
        let error = NSDecimalDivide(&result, &a, &b, .plain)
        return isFatal(error) ? nil : result
    }

    private static func isFatal(_ error: NSDecimalNumber.CalculationError) -> Bool {
        switch error {
        case .overflow, .divideByZero:
            true
        case .noError, .lossOfPrecision, .underflow:
            false
        @unknown default:
            true
        }
    }
}
