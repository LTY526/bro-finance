import Testing
@testable import BroFinance

@Test func calculatorEmptyAndInitialCents() {
    let empty = CalculatorEngine()
    #expect(empty.displayText == "0")
    #expect(empty.evaluatedCents == nil)
    #expect(empty.isEmpty)

    let zero = CalculatorEngine(initialCents: 0)
    #expect(zero.displayText == "0")
    #expect(zero.evaluatedCents == nil)

    let negative = CalculatorEngine(initialCents: -500)
    #expect(negative.displayText == "0")
    #expect(negative.evaluatedCents == nil)

    var existing = CalculatorEngine(initialCents: 1_570)
    #expect(existing.displayText == "15.70")
    #expect(existing.evaluatedCents == 1_570)

    // Backspace edits existing value
    existing.press(.backspace)
    #expect(existing.displayText == "15.7")
    #expect(existing.evaluatedCents == 1_570)

    // Pressing digit right after init replaces existing value cleanly
    var replace = CalculatorEngine(initialCents: 1_570)
    replace.press(.digit(4))
    #expect(replace.displayText == "4")
    #expect(replace.evaluatedCents == 400)

    // Pressing operator right after init continues from existing value
    var extend = CalculatorEngine(initialCents: 1_570)
    extend.press(.op(.add))
    extend.press(.digit(2))
    #expect(extend.displayText == "15.70 + 2")
    #expect(extend.evaluatedCents == 1_770)
}

@Test func calculatorDigitDecimalAndDoubleZeroRules() {
    var calc = CalculatorEngine()
    calc.press(.digit(0))
    calc.press(.digit(0))
    calc.press(.doubleZero)
    #expect(calc.displayText == "0")
    #expect(calc.evaluatedCents == nil)

    calc.press(.digit(1))
    calc.press(.digit(2))
    calc.press(.decimal)
    calc.press(.decimal) // ignored duplicate decimal
    calc.press(.digit(5))
    calc.press(.digit(0))
    calc.press(.digit(9)) // ignored >2 decimal places
    #expect(calc.displayText == "12.50")
    #expect(calc.evaluatedCents == 1_250)

    calc.press(.clear)
    calc.press(.decimal)
    calc.press(.digit(5))
    #expect(calc.displayText == "0.5")
    #expect(calc.evaluatedCents == 50)

    // Double zero completes 2 decimal places without exceeding them
    calc.press(.doubleZero)
    #expect(calc.displayText == "0.50")
    #expect(calc.evaluatedCents == 50)

    // Double zero on whole number appends two zeros
    calc.press(.clear)
    calc.press(.digit(5))
    calc.press(.doubleZero)
    #expect(calc.displayText == "500")
    #expect(calc.evaluatedCents == 50_000)

    // Double zero right after decimal adds .00
    calc.press(.clear)
    calc.press(.digit(7))
    calc.press(.decimal)
    calc.press(.doubleZero)
    #expect(calc.displayText == "7.00")
    #expect(calc.evaluatedCents == 700)
}

@Test func calculatorExpressionsPrecedenceAndEquals() {
    var calc = CalculatorEngine()
    // 12.50 + 3.20 = 15.70
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(2), .decimal, .digit(5), .digit(0),
        .op(.add),
        .digit(3), .decimal, .digit(2), .digit(0)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "12.50 + 3.20")
    #expect(calc.evaluatedCents == 1_570)
    #expect(calc.hasOperator)

    calc.press(.equals)
    #expect(calc.displayText == "15.70")
    #expect(calc.evaluatedCents == 1_570)
    #expect(!calc.hasOperator)

    // Operator precedence: 10 + 5 × 2 = 20.00
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(0), .op(.add), .digit(5), .op(.multiply), .digit(2)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "10 + 5 × 2")
    #expect(calc.evaluatedCents == 2_000)

    // Operator replacement: 10 + -> 10 - 3 = 7.00
    calc.press(.clear)
    calc.press(.digit(1))
    calc.press(.digit(0))
    calc.press(.op(.add))
    calc.press(.op(.subtract))
    calc.press(.digit(3))
    #expect(calc.displayText == "10 - 3")
    #expect(calc.evaluatedCents == 700)

    // Trailing operator evaluates prefix safely
    calc.press(.op(.multiply))
    #expect(calc.displayText == "10 - 3 ×")
    #expect(calc.evaluatedCents == 700)
}

@Test func calculatorRoundingHalfAwayFromZero() {
    // 2.01 ÷ 2 = 1.005 -> rounds half-away-from-zero to 1.01 (101 cents)
    var calc = CalculatorEngine()
    for key: CalculatorEngine.Key in [
        .digit(2), .decimal, .digit(0), .digit(1), .op(.divide), .digit(2)
    ] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == 101)

    // 10 ÷ 3 = 3.333... -> 333 cents
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(1), .digit(0), .op(.divide), .digit(3)] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == 333)

    // 20 ÷ 3 = 6.666... -> 667 cents
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(2), .digit(0), .op(.divide), .digit(3)] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == 667)

    // 1 ÷ 200 = 0.005 -> rounds half-away-from-zero to 1 cent
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(1), .op(.divide), .digit(2), .doubleZero] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == 1)
}

@Test func calculatorEdgeCasesZeroNegativeDivByZeroOverflowAndBackspace() {
    var calc = CalculatorEngine()
    // Leading operator ignored
    calc.press(.op(.add))
    #expect(calc.displayText == "0")
    #expect(calc.evaluatedCents == nil)

    // Result == 0 -> nil
    for key: CalculatorEngine.Key in [.digit(5), .op(.subtract), .digit(5)] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == nil)

    // Result < 0 -> nil
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(3), .op(.subtract), .digit(1), .digit(0)] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == nil)

    // Division by zero -> nil, pressing = keeps expression intact so user can backspace
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(1), .digit(0), .op(.divide), .digit(0)] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == nil)
    calc.press(.equals)
    #expect(calc.displayText == "10 ÷ 0")
    calc.press(.backspace)
    calc.press(.digit(2))
    #expect(calc.evaluatedCents == 500)

    // Overflow -> nil (9999999999 × 9999999999 exceeds Int64 cents)
    calc.press(.clear)
    for _ in 0..<10 { calc.press(.digit(9)) }
    calc.press(.op(.multiply))
    for _ in 0..<10 { calc.press(.digit(9)) }
    #expect(calc.evaluatedCents == nil)

    // Backspace deletes across operators and digits cleanly
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(1), .digit(2), .op(.add), .digit(3)] {
        calc.press(key)
    }
    calc.press(.backspace) // "12 +"
    #expect(calc.displayText == "12 +")
    calc.press(.backspace) // "12"
    #expect(calc.displayText == "12")
    calc.press(.backspace) // "1"
    #expect(calc.displayText == "1")
    calc.press(.backspace) // "0" (empty)
    #expect(calc.displayText == "0")
    #expect(calc.evaluatedCents == nil)
}
