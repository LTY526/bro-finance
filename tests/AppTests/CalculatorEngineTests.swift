import Testing
@testable import BroFinance

@Test func calculatorEmptyAndInitialCents() {
    let empty = CalculatorEngine()
    #expect(empty.displayText == "0.00")
    #expect(empty.evaluatedCents == nil)
    #expect(empty.isEmpty)

    let zero = CalculatorEngine(initialCents: 0)
    #expect(zero.displayText == "0.00")
    #expect(zero.evaluatedCents == nil)
    #expect(zero.isEmpty)

    let negative = CalculatorEngine(initialCents: -500)
    #expect(negative.displayText == "0.00")
    #expect(negative.evaluatedCents == nil)
    #expect(negative.isEmpty)

    var existing = CalculatorEngine(initialCents: 20_050)
    #expect(existing.displayText == "200.50")
    #expect(existing.evaluatedCents == 20_050)
    #expect(!existing.isEmpty)

    // Decimal key is a safe no-op on pre-populated money value
    existing.press(.decimal)
    #expect(existing.displayText == "200.50")
    #expect(existing.evaluatedCents == 20_050)

    // Backspace shifts existing value right one place, then digits shift onto it
    existing.press(.backspace)
    #expect(existing.displayText == "20.05")
    #expect(existing.evaluatedCents == 2_005)
    existing.press(.digit(9))
    #expect(existing.displayText == "200.59")
    #expect(existing.evaluatedCents == 20_059)

    // Clear resets pre-populated value to 0.00
    existing.press(.clear)
    #expect(existing.displayText == "0.00")
    #expect(existing.evaluatedCents == nil)
    #expect(existing.isEmpty)

    // Typing digits right after init replaces pre-populated share cleanly
    var replace = CalculatorEngine(initialCents: 5_000)
    for key: CalculatorEngine.Key in [.digit(3), .digit(6), .digit(7), .digit(5)] {
        replace.press(key)
    }
    #expect(replace.displayText == "36.75")
    #expect(replace.evaluatedCents == 3_675)

    // Leading 0 or 00 right after init resets to 0.00 so typing 0.50 works naturally
    var replaceWithZero = CalculatorEngine(initialCents: 5_000)
    replaceWithZero.press(.digit(0))
    #expect(replaceWithZero.displayText == "0.00")
    #expect(replaceWithZero.evaluatedCents == nil)
    replaceWithZero.press(.digit(5))
    replaceWithZero.press(.digit(0))
    #expect(replaceWithZero.displayText == "0.50")
    #expect(replaceWithZero.evaluatedCents == 50)

    var replaceWithDoubleZero = CalculatorEngine(initialCents: 5_000)
    replaceWithDoubleZero.press(.doubleZero)
    #expect(replaceWithDoubleZero.displayText == "0.00")
    #expect(replaceWithDoubleZero.evaluatedCents == nil)

    // Pressing operator right after init continues from existing value
    var extendAdd = CalculatorEngine(initialCents: 20_050)
    extendAdd.press(.op(.add))
    extendAdd.press(.digit(5))
    extendAdd.press(.doubleZero)
    #expect(extendAdd.displayText == "200.50 + 5.00")
    #expect(extendAdd.evaluatedCents == 20_550)

    var extendDiv = CalculatorEngine(initialCents: 20_050)
    extendDiv.press(.op(.divide))
    extendDiv.press(.digit(2))
    #expect(extendDiv.displayText == "200.50 ÷ 2")
    #expect(extendDiv.evaluatedCents == 10_025)
}

@Test func calculatorCentShiftDigitsDoubleZeroAndDecimalNoOp() {
    var calc = CalculatorEngine()
    // Leading zeros and decimal key stay at 0.00
    calc.press(.digit(0))
    calc.press(.digit(0))
    calc.press(.doubleZero)
    calc.press(.decimal)
    #expect(calc.displayText == "0.00")
    #expect(calc.evaluatedCents == nil)
    #expect(calc.isEmpty)

    // Right-to-left cent-shift: 2 -> 0 -> 0 -> 5 -> 0 = 200.50
    calc.press(.digit(2))
    #expect(calc.displayText == "0.02")
    #expect(calc.evaluatedCents == 2)

    calc.press(.digit(0))
    #expect(calc.displayText == "0.20")
    #expect(calc.evaluatedCents == 20)

    calc.press(.digit(0))
    #expect(calc.displayText == "2.00")
    #expect(calc.evaluatedCents == 200)

    calc.press(.decimal) // safe no-op on money operand
    #expect(calc.displayText == "2.00")
    #expect(calc.evaluatedCents == 200)

    calc.press(.digit(5))
    #expect(calc.displayText == "20.05")
    #expect(calc.evaluatedCents == 2_005)

    calc.press(.digit(0))
    #expect(calc.displayText == "200.50")
    #expect(calc.evaluatedCents == 20_050)

    // Double zero shifts left two places: 2 -> 0 -> 00 = 20.00
    calc.press(.clear)
    calc.press(.digit(2))
    calc.press(.digit(0))
    calc.press(.doubleZero)
    #expect(calc.displayText == "20.00")
    #expect(calc.evaluatedCents == 2_000)

    // Double zero chained: 2 -> 00 -> 00 = 200.00
    calc.press(.clear)
    calc.press(.digit(2))
    calc.press(.doubleZero)
    #expect(calc.displayText == "2.00")
    calc.press(.doubleZero)
    #expect(calc.displayText == "200.00")
    #expect(calc.evaluatedCents == 20_000)
}

@Test func calculatorBackspaceShiftAndOperatorRemoval() {
    var calc = CalculatorEngine()
    for key: CalculatorEngine.Key in [.digit(2), .digit(0), .digit(0), .digit(5), .digit(0)] {
        calc.press(key)
    }
    #expect(calc.displayText == "200.50")

    calc.press(.backspace)
    #expect(calc.displayText == "20.05")
    calc.press(.backspace)
    #expect(calc.displayText == "2.00")
    calc.press(.backspace)
    #expect(calc.displayText == "0.20")
    calc.press(.backspace)
    #expect(calc.displayText == "0.02")
    calc.press(.backspace)
    #expect(calc.displayText == "0.00")
    #expect(calc.evaluatedCents == nil)
    #expect(calc.isEmpty)

    // Extra backspace at 0.00 stays 0.00
    calc.press(.backspace)
    #expect(calc.displayText == "0.00")
    #expect(calc.isEmpty)

    // Backspace across money operand and operator: 12.50 + 0.05 -> 12.50 + -> 12.50 -> 1.25
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(2), .digit(5), .digit(0),
        .op(.add),
        .digit(5)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "12.50 + 0.05")
    calc.press(.backspace)
    #expect(calc.displayText == "12.50 +")
    calc.press(.backspace)
    #expect(calc.displayText == "12.50")
    calc.press(.backspace)
    #expect(calc.displayText == "1.25")
    #expect(calc.evaluatedCents == 125)

    // Backspace across scalar operand and operator: 100.00 ÷ 4 -> 100.00 ÷ -> 100.00
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(1), .doubleZero, .doubleZero, .op(.divide), .digit(4)] {
        calc.press(key)
    }
    #expect(calc.displayText == "100.00 ÷ 4")
    calc.press(.backspace)
    #expect(calc.displayText == "100.00 ÷")
    calc.press(.backspace)
    #expect(calc.displayText == "100.00")
    #expect(calc.evaluatedCents == 10_000)
}

@Test func calculatorMoneyAddSubtractAndScalarMultiplyDivide() {
    var calc = CalculatorEngine()
    // 12.50 + 3.50 = 16.00 (both operands use cent-shift)
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(2), .digit(5), .digit(0),
        .op(.add),
        .digit(3), .digit(5), .digit(0)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "12.50 + 3.50")
    #expect(calc.evaluatedCents == 1_600)
    #expect(calc.hasOperator)

    calc.press(.equals)
    #expect(calc.displayText == "16.00")
    #expect(calc.evaluatedCents == 1_600)
    #expect(!calc.hasOperator)

    // Subtraction with cent-shift and leading zero: 16.00 - 0.50 = 15.50
    calc.press(.op(.subtract))
    calc.press(.decimal) // safe no-op after -
    calc.press(.digit(0))
    calc.press(.digit(5))
    calc.press(.digit(0))
    #expect(calc.displayText == "16.00 - 0.50")
    #expect(calc.evaluatedCents == 1_550)

    // Division with plain scalar operand: 100.00 ÷ 4 = 25.00
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(0), .digit(0), .digit(0), .digit(0),
        .op(.divide),
        .digit(4)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "100.00 ÷ 4")
    #expect(calc.evaluatedCents == 2_500)
    calc.press(.equals)
    #expect(calc.displayText == "25.00")
    #expect(calc.evaluatedCents == 2_500)

    // Result after equals is a money operand ready for further math or backspace
    calc.press(.op(.add))
    calc.press(.digit(5))
    calc.press(.doubleZero)
    calc.press(.equals)
    #expect(calc.displayText == "30.00")
    #expect(calc.evaluatedCents == 3_000)

    // Multiplication with decimal scalar operand: 100.00 × 1.06 = 106.00
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(0), .digit(0), .digit(0), .digit(0),
        .op(.multiply),
        .digit(1), .decimal, .decimal, .digit(0), .digit(6)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "100.00 × 1.06")
    #expect(calc.evaluatedCents == 10_600)
    calc.press(.equals)
    #expect(calc.displayText == "106.00")
    #expect(calc.evaluatedCents == 10_600)

    // Multiplication with leading decimal scalar: 100.00 × .5 = 50.00
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(1), .doubleZero, .doubleZero,
        .op(.multiply),
        .decimal, .digit(5)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "100.00 × 0.5")
    #expect(calc.evaluatedCents == 5_000)
}

@Test func calculatorPrecedenceOperatorReplacementAndTrailingOperator() {
    var calc = CalculatorEngine()
    // Operator precedence: 10.00 + 5.00 × 2 = 20.00
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(0), .doubleZero,
        .op(.add),
        .digit(5), .doubleZero,
        .op(.multiply),
        .digit(2)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "10.00 + 5.00 × 2")
    #expect(calc.evaluatedCents == 2_000)

    // Operator replacement: 10.00 + -> 10.00 - 3.00 = 7.00
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(0), .doubleZero,
        .op(.add),
        .op(.subtract),
        .digit(3), .doubleZero
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "10.00 - 3.00")
    #expect(calc.evaluatedCents == 700)

    // Trailing operator evaluates prefix safely
    calc.press(.op(.multiply))
    #expect(calc.displayText == "10.00 - 3.00 ×")
    #expect(calc.evaluatedCents == 700)

    // Replacing + with × switches next operand to scalar
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(0), .doubleZero,
        .op(.add),
        .op(.multiply),
        .digit(2)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "10.00 × 2")
    #expect(calc.evaluatedCents == 2_000)
}

@Test func calculatorRoundingHalfAwayFromZero() {
    // 2.01 ÷ 2 = 1.005 -> rounds half-away-from-zero to 1.01 (101 cents)
    var calc = CalculatorEngine()
    for key: CalculatorEngine.Key in [
        .digit(2), .digit(0), .digit(1), .op(.divide), .digit(2)
    ] {
        calc.press(key)
    }
    #expect(calc.displayText == "2.01 ÷ 2")
    #expect(calc.evaluatedCents == 101)

    // 10.00 ÷ 3 = 3.333... -> 333 cents
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(1), .digit(0), .doubleZero, .op(.divide), .digit(3)] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == 333)

    // 20.00 ÷ 3 = 6.666... -> 667 cents
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(2), .digit(0), .doubleZero, .op(.divide), .digit(3)] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == 667)

    // 1.00 ÷ 200 = 0.005 -> rounds half-away-from-zero to 1 cent
    calc.press(.clear)
    for key: CalculatorEngine.Key in [.digit(1), .doubleZero, .op(.divide), .digit(2), .doubleZero] {
        calc.press(key)
    }
    #expect(calc.displayText == "1.00 ÷ 200")
    #expect(calc.evaluatedCents == 1)
}

@Test func calculatorEdgeCasesZeroNegativeDivByZeroAndOverflowBounds() {
    var calc = CalculatorEngine()
    // Leading operator ignored
    calc.press(.op(.add))
    #expect(calc.displayText == "0.00")
    #expect(calc.evaluatedCents == nil)

    // Result == 0 -> nil
    for key: CalculatorEngine.Key in [
        .digit(5), .doubleZero, .op(.subtract), .digit(5), .doubleZero
    ] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == nil)

    // Result < 0 -> nil
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(3), .doubleZero, .op(.subtract), .digit(1), .digit(0), .doubleZero
    ] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == nil)

    // Division by zero -> nil, pressing = keeps expression intact so user can backspace
    calc.press(.clear)
    for key: CalculatorEngine.Key in [
        .digit(1), .digit(0), .doubleZero, .op(.divide), .digit(0)
    ] {
        calc.press(key)
    }
    #expect(calc.evaluatedCents == nil)
    calc.press(.equals)
    #expect(calc.displayText == "10.00 ÷ 0")
    calc.press(.backspace)
    calc.press(.digit(2))
    #expect(calc.evaluatedCents == 500)

    // Max money limit on digit and doubleZero shift (1_000_000_000_000 cents = 10000000000.00)
    var atLimit = CalculatorEngine(initialCents: 10_000_000_000) // 100000000.00
    atLimit.press(.backspace) // 10000000.00 (clears replaceOnNextDigit)
    atLimit.press(.digit(0))  // 100000000.00
    atLimit.press(.doubleZero) // 10000000000.00 == maxMoneyCents
    #expect(atLimit.evaluatedCents == CalculatorEngine.maxMoneyCents)
    #expect(atLimit.displayText == "10000000000.00")

    // Further digit or doubleZero is ignored without corrupting value
    atLimit.press(.digit(5))
    atLimit.press(.doubleZero)
    #expect(atLimit.evaluatedCents == CalculatorEngine.maxMoneyCents)
    #expect(atLimit.displayText == "10000000000.00")

    // Double zero ignored when × 100 would exceed maxMoneyCents
    var nearLimit = CalculatorEngine(initialCents: 10_000_000_001) // 100000000.01
    nearLimit.press(.backspace) // 10000000.00
    nearLimit.press(.digit(1))  // 100000000.01
    nearLimit.press(.doubleZero) // would be 1_000_000_000_100 > maxMoneyCents -> ignored
    #expect(nearLimit.evaluatedCents == 10_000_000_001)
    #expect(nearLimit.displayText == "100000000.01")

    // Expression overflow (> maxMoneyCents and Int64 overflow) -> nil
    calc.press(.clear)
    calc = CalculatorEngine(initialCents: CalculatorEngine.maxMoneyCents)
    calc.press(.op(.multiply))
    calc.press(.digit(2))
    #expect(calc.evaluatedCents == nil)

    calc.press(.clear)
    for _ in 0..<12 { calc.press(.digit(9)) }
    calc.press(.op(.multiply))
    for _ in 0..<10 { calc.press(.digit(9)) }
    #expect(calc.evaluatedCents == nil)
}

@Test func bidirectionalFXConversion() {
    var fx = FXConversion(rate: 3.5432)
    #expect(fx.converted(100_00) == 354_32)
    fx.setConverted(300_00, for: 100_00)
    #expect(fx.rate == 3)
    fx.setRate(3.25)
    #expect(fx.converted(100_00) == 325_00)
    #expect(fx.converted(200_00) == 650_00)
    fx.setRate(3.5432)
    #expect(fx.converted(100_00) == 354_32)
}

@Test func fxGuardsAndStoredCredit() {
    var fx = FXConversion(rate: 1.005, original: 100, credited: 100)
    #expect(fx.converted(100) == 100)
    fx.setConverted(100, for: 0)
    #expect(fx.rate == 1.005)
    #expect(fx.converted(0) == nil)
    fx.setRate(1.005)
    #expect(fx.converted(100) == 101)
    fx.setRate(1.125)
    #expect(fx.converted(100) == 113)
    for rate in [0, -1, Double.infinity, Double.nan, 1e30] {
        fx.setRate(rate)
        #expect(fx.converted(100) == nil)
    }
}

@Test func fxRateKeypadReplacesAndLimitsPrecision() {
    var input = FXRateInput()
    var rate = 3.5432
    for key in [CalculatorEngine.Key.digit(3), .decimal, .digit(2), .decimal, .digit(5)] {
        rate = input.press(key, currentRate: rate)
    }
    #expect(rate == 3.25)
    for key in [CalculatorEngine.Key.doubleZero, .doubleZero, .digit(9)] {
        rate = input.press(key, currentRate: rate)
    }
    #expect(input.text == "3.250000")
    #expect(input.press(.clear, currentRate: rate) == 0)
    #expect(input.press(.decimal, currentRate: 0) == 0)
    #expect(input.press(.digit(5), currentRate: 0) == 0.5)
}

@Test func calculatorZeroValueSupportPreservesPositiveDefault() {
    let empty = CalculatorEngine()
    #expect(empty.evaluatedCents == nil)
    #expect(empty.evaluatedCentsAllowingZero == 0)

    var zeroInit = CalculatorEngine(initialCents: 0, allowsZero: true)
    #expect(zeroInit.displayText == "0.00")
    #expect(zeroInit.evaluatedCents == nil)
    #expect(zeroInit.evaluatedCentsAllowingZero == 0)

    // 5.00 - 5.00 evaluates to 0 with evaluatedCentsAllowingZero, while evaluatedCents stays nil
    for key: CalculatorEngine.Key in [.digit(5), .doubleZero, .op(.subtract), .digit(5), .doubleZero] {
        zeroInit.press(key)
    }
    #expect(zeroInit.evaluatedCents == nil)
    #expect(zeroInit.evaluatedCentsAllowingZero == 0)

    // Pressing equals with allowsZero == true collapses cleanly to 0.00
    zeroInit.press(.equals)
    #expect(zeroInit.displayText == "0.00")
    #expect(zeroInit.evaluatedCentsAllowingZero == 0)

    // Rounding down to 0.00 (1.00 ÷ 1000) returns 0 for evaluatedCentsAllowingZero and nil for evaluatedCents
    var tiny = CalculatorEngine(allowsZero: true)
    for key: CalculatorEngine.Key in [.digit(1), .doubleZero, .op(.divide), .digit(1), .digit(0), .digit(0), .digit(0)] {
        tiny.press(key)
    }
    #expect(tiny.evaluatedCents == nil)
    #expect(tiny.evaluatedCentsAllowingZero == 0)

    // Negative results, division by zero, and overflow still return nil even when allowing zero
    var negative = CalculatorEngine(allowsZero: true)
    for key: CalculatorEngine.Key in [.digit(3), .doubleZero, .op(.subtract), .digit(8), .doubleZero] {
        negative.press(key)
    }
    #expect(negative.evaluatedCents == nil)
    #expect(negative.evaluatedCentsAllowingZero == nil)

    var divByZero = CalculatorEngine(allowsZero: true)
    for key: CalculatorEngine.Key in [.digit(1), .doubleZero, .op(.divide), .digit(0)] {
        divByZero.press(key)
    }
    #expect(divByZero.evaluatedCents == nil)
    #expect(divByZero.evaluatedCentsAllowingZero == nil)

    var overflow = CalculatorEngine(initialCents: CalculatorEngine.maxMoneyCents, allowsZero: true)
    overflow.press(.op(.multiply))
    overflow.press(.digit(2))
    #expect(overflow.evaluatedCents == nil)
    #expect(overflow.evaluatedCentsAllowingZero == nil)

    // Positive values match identically
    let positive = CalculatorEngine(initialCents: 12_345, allowsZero: true)
    #expect(positive.evaluatedCents == 12_345)
    #expect(positive.evaluatedCentsAllowingZero == 12_345)
}

@Test func calculatorContextualScalarDecimalAndTrailingOperator() {
    var calc = CalculatorEngine()
    #expect(!calc.expectsScalarDecimal)
    #expect(calc.trailingOperator == nil)

    calc.press(.digit(1))
    calc.press(.digit(0))
    calc.press(.doubleZero)
    #expect(!calc.expectsScalarDecimal)
    #expect(calc.trailingOperator == nil)

    calc.press(.op(.add))
    #expect(!calc.expectsScalarDecimal)
    #expect(calc.trailingOperator == .add)

    calc.press(.op(.multiply))
    #expect(calc.expectsScalarDecimal)
    #expect(calc.trailingOperator == .multiply)

    calc.press(.digit(1))
    #expect(calc.expectsScalarDecimal)
    #expect(calc.trailingOperator == nil)

    calc.press(.decimal)
    calc.press(.digit(0))
    calc.press(.digit(6))
    #expect(calc.displayText == "10.00 × 1.06")
    #expect(calc.evaluatedCents == 1_060)
    #expect(calc.expectsScalarDecimal)

    calc.press(.equals)
    #expect(!calc.expectsScalarDecimal)
    #expect(calc.trailingOperator == nil)

    calc.press(.op(.divide))
    #expect(calc.expectsScalarDecimal)
    calc.press(.backspace)
    #expect(!calc.expectsScalarDecimal)
}

@Test func transactionTrayNativeSequenceOrdering() {
    #expect(
        TransactionTrayField.nativeSequence(for: .expense, locked: false)
            == [.date, .amount, .account, .category, .note]
    )
    #expect(
        TransactionTrayField.nativeSequence(for: .income, locked: false)
            == [.date, .amount, .account, .category, .note]
    )
    #expect(
        TransactionTrayField.nativeSequence(for: .transfer, locked: false)
            == [.date, .amount, .from, .to, .note]
    )
    #expect(TransactionTrayField.nativeSequence(for: .expense, locked: true) == [.category, .note])
    #expect(TransactionTrayField.nativeSequence(for: .transfer, locked: true) == [.note])
}
