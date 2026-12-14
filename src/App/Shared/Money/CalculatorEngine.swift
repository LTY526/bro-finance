import Foundation

struct CalculatorEngine: Sendable, Equatable {
    enum Operator: String, Sendable, Equatable, CaseIterable {
        case add = "+"
        case subtract = "-"
        case multiply = "×"
        case divide = "÷"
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
        case number(String)
        case op(Operator)
    }

    private static let maxIntegerDigits = 10

    private var tokens: [Token] = []
    private var replaceOnNextDigit = false

    init(initialCents: Int64? = nil) {
        if let cents = initialCents, cents > 0 {
            tokens = [.number(Self.formatCents(cents))]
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

    var displayText: String {
        guard !tokens.isEmpty else { return "0" }
        return tokens.map { token in
            switch token {
            case .number(let text): text
            case .op(let op): op.rawValue
            }
        }.joined(separator: " ")
    }

    var evaluatedCents: Int64? {
        var active = tokens
        if case .op = active.last {
            active.removeLast()
        }
        guard !active.isEmpty else { return nil }

        var values: [Decimal] = []
        var operators: [Operator] = []

        for (index, token) in active.enumerated() {
            if index.isMultiple(of: 2) {
                guard case .number(let raw) = token,
                      let decimal = Self.parseDecimal(raw) else { return nil }
                values.append(decimal)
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

        guard !rounded.isNaN, rounded > 0 else { return nil }
        return Int64(rounded.description)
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
        let char = String(digit)
        if case .number(var current) = tokens.last {
            if let dotIndex = current.firstIndex(of: ".") {
                let fractionCount = current.distance(from: current.index(after: dotIndex), to: current.endIndex)
                guard fractionCount < 2 else { return }
                current.append(char)
            } else if current == "0" {
                guard digit != 0 else { return }
                current = char
            } else {
                guard current.count < Self.maxIntegerDigits else { return }
                current.append(char)
            }
            tokens[tokens.count - 1] = .number(current)
        } else {
            tokens.append(.number(char))
        }
    }

    private mutating func appendDoubleZero() {
        if replaceOnNextDigit {
            tokens = [.number("0")]
            replaceOnNextDigit = false
            return
        }
        if case .number(var current) = tokens.last {
            if let dotIndex = current.firstIndex(of: ".") {
                let fractionCount = current.distance(from: current.index(after: dotIndex), to: current.endIndex)
                let zeros = max(0, 2 - fractionCount)
                guard zeros > 0 else { return }
                current.append(String(repeating: "0", count: zeros))
            } else if current == "0" {
                return
            } else {
                let zeros = min(2, max(0, Self.maxIntegerDigits - current.count))
                guard zeros > 0 else { return }
                current.append(String(repeating: "0", count: zeros))
            }
            tokens[tokens.count - 1] = .number(current)
        } else {
            tokens.append(.number("0"))
        }
    }

    private mutating func appendDecimal() {
        if replaceOnNextDigit {
            tokens = [.number("0.")]
            replaceOnNextDigit = false
            return
        }
        if case .number(var current) = tokens.last {
            guard !current.contains(".") else { return }
            current.append(".")
            tokens[tokens.count - 1] = .number(current)
        } else {
            tokens.append(.number("0."))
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
        guard let cents = evaluatedCents else { return }
        tokens = [.number(Self.formatCents(cents))]
        replaceOnNextDigit = true
    }

    private mutating func deleteBackward() {
        replaceOnNextDigit = false
        guard let last = tokens.last else { return }
        switch last {
        case .op:
            tokens.removeLast()
        case .number(var current):
            current.removeLast()
            if current.isEmpty {
                tokens.removeLast()
            } else {
                tokens[tokens.count - 1] = .number(current)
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
