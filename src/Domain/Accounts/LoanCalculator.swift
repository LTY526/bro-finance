import Foundation

public struct LoanSummary: Sendable, Equatable {
    public let method: LoanInterestMethod
    public let currentAnnualRate: Double
    public let originalPrincipal: Int64
    public let remainingPrincipal: Int64
    public let calculatedMonthlyPayment: Int64
    public let scheduledMonthlyPayment: Int64
    public let totalRepayable: Int64
    public let totalInterest: Int64
    public let nextPaymentPrincipal: Int64
    public let nextPaymentInterest: Int64
    public let paidInstallments: Int
    public let tenureMonths: Int
    public let estimatedRemainingMonths: Int
    public let estimatedPayoffDate: Date?
    public let progressFraction: Double
}

public enum LoanCalculator {
    public static func calculate(
        config: LoanConfig,
        currentBalanceCents: Int64,
        asOf: Date = .now,
        calendar: Calendar = .current
    ) -> LoanSummary {
        let remainingPrincipal: Int64 = currentBalanceCents < 0
            ? Int64(clamping: currentBalanceCents.magnitude)
            : 0
        let rate = config.annualRate(asOf: asOf)
        let months = max(1, config.tenureMonths)
        let paid = max(0, config.paidInstallments)

        switch config.interestMethod {
        case .simple:
            let progress: Double = config.originalPrincipal > 0
                ? min(1, max(0, (Double(config.originalPrincipal) - Double(remainingPrincipal)) / Double(config.originalPrincipal)))
                : (remainingPrincipal == 0 ? 1 : 0)
            return LoanSummary(
                method: .simple,
                currentAnnualRate: rate,
                originalPrincipal: config.originalPrincipal,
                remainingPrincipal: remainingPrincipal,
                calculatedMonthlyPayment: 0,
                scheduledMonthlyPayment: config.monthlyPaymentOverride ?? 0,
                totalRepayable: config.originalPrincipal,
                totalInterest: 0,
                nextPaymentPrincipal: 0,
                nextPaymentInterest: 0,
                paidInstallments: paid,
                tenureMonths: months,
                estimatedRemainingMonths: 0,
                estimatedPayoffDate: nil,
                progressFraction: progress
            )

        case .reducingBalance:
            let calcPayment = reducingBalanceMonthlyPayment(
                principal: config.originalPrincipal,
                annualRatePercent: rate,
                tenureMonths: months
            )
            let payment = config.monthlyPaymentOverride ?? calcPayment
            let monthlyRate = rate / 100.0 / 12.0
            let nextInterest = remainingPrincipal > 0
                ? safeInt64(Double(remainingPrincipal) * monthlyRate)
                : 0
            let nextPrincipal = remainingPrincipal > 0
                ? min(remainingPrincipal, max(0, payment - nextInterest))
                : 0

            let simMonths = simulateReducingBalance(
                remainingPrincipal: remainingPrincipal,
                monthlyPayment: payment,
                monthlyRate: monthlyRate,
                maxMonths: 1200
            )
            let estMonths = simMonths ?? 0
            let nominalTotalRepayable = Int64(clamping: Int128(calcPayment) * Int128(months))
            let totalInterest = max(0, nominalTotalRepayable - config.originalPrincipal)
            let payoffDate: Date? = simMonths.flatMap { m in
                m > 0 ? calendar.date(byAdding: .month, value: m, to: asOf) : nil
            }
            let progress: Double = config.originalPrincipal > 0
                ? min(1, max(0, (Double(config.originalPrincipal) - Double(remainingPrincipal)) / Double(config.originalPrincipal)))
                : (remainingPrincipal == 0 ? 1 : 0)

            return LoanSummary(
                method: .reducingBalance,
                currentAnnualRate: rate,
                originalPrincipal: config.originalPrincipal,
                remainingPrincipal: remainingPrincipal,
                calculatedMonthlyPayment: calcPayment,
                scheduledMonthlyPayment: payment,
                totalRepayable: nominalTotalRepayable,
                totalInterest: totalInterest,
                nextPaymentPrincipal: nextPrincipal,
                nextPaymentInterest: nextInterest,
                paidInstallments: paid,
                tenureMonths: months,
                estimatedRemainingMonths: estMonths,
                estimatedPayoffDate: payoffDate,
                progressFraction: progress
            )

        case .flatRate:
            let years = Double(months) / 12.0
            let totalInterest = safeInt64(Double(config.originalPrincipal) * (rate / 100.0) * years)
            let totalRepayable = Int64(clamping: Int128(config.originalPrincipal) + Int128(totalInterest))
            let calcPayment = safeInt64(Double(totalRepayable) / Double(months))
            let payment = config.monthlyPaymentOverride ?? calcPayment

            // Rule of 78 interest allocation for next installment k = paid + 1 (0 if tenure elapsed)
            let nextInterest: Int64 = {
                guard remainingPrincipal > 0, paid < months else { return 0 }
                let nextK = paid + 1
                let sumOfDigits = Double(months) * Double(months + 1) / 2.0
                guard sumOfDigits > 0 else { return 0 }
                return safeInt64(Double(totalInterest) * Double(months - nextK + 1) / sumOfDigits)
            }()
            let nextPrincipal = remainingPrincipal > 0
                ? min(remainingPrincipal, max(0, payment - nextInterest))
                : 0
            let (estMonths, withinCap): (Int, Bool) = {
                guard remainingPrincipal > 0 else { return (0, false) }
                if payment > 0 {
                    let rem128 = Int128(remainingPrincipal)
                    let pay128 = Int128(payment)
                    let ceilMonths = (rem128 + pay128 - 1) / pay128
                    if ceilMonths <= Int128(600) {
                        return (max(1, Int(ceilMonths)), true)
                    }
                    return (600, false)
                }
                let rem = max(0, months - paid)
                return (min(600, rem), rem > 0 && rem <= 600)
            }()
            let payoffDate: Date? = withinCap && estMonths > 0
                ? calendar.date(byAdding: .month, value: estMonths, to: asOf)
                : nil
            // Use totalRepayable monotonically so progress never jumps backwards as remainingPrincipal crosses originalPrincipal.
            let progress: Double = totalRepayable > 0
                ? min(1, max(0, (Double(totalRepayable) - Double(remainingPrincipal)) / Double(totalRepayable)))
                : (remainingPrincipal == 0 ? 1 : 0)

            return LoanSummary(
                method: .flatRate,
                currentAnnualRate: rate,
                originalPrincipal: config.originalPrincipal,
                remainingPrincipal: remainingPrincipal,
                calculatedMonthlyPayment: calcPayment,
                scheduledMonthlyPayment: payment,
                totalRepayable: totalRepayable,
                totalInterest: totalInterest,
                nextPaymentPrincipal: nextPrincipal,
                nextPaymentInterest: nextInterest,
                paidInstallments: paid,
                tenureMonths: months,
                estimatedRemainingMonths: estMonths,
                estimatedPayoffDate: payoffDate,
                progressFraction: progress
            )
        }
    }

    public static func reducingBalanceMonthlyPayment(
        principal: Int64,
        annualRatePercent: Double,
        tenureMonths: Int
    ) -> Int64 {
        guard principal > 0, tenureMonths > 0 else { return 0 }
        let n = Double(tenureMonths)
        let r = annualRatePercent / 100.0 / 12.0
        guard r > 0 else {
            return safeInt64(Double(principal) / n)
        }
        let factor = pow(1.0 + r, n)
        if factor.isInfinite {
            return safeInt64(Double(principal) * r)
        }
        guard factor.isFinite, factor > 1.0 else {
            return safeInt64(Double(principal) / n)
        }
        let payment = Double(principal) * (r * factor) / (factor - 1.0)
        return safeInt64(payment)
    }

    private static func safeInt64(_ value: Double) -> Int64 {
        guard value.isFinite else { return 0 }
        let rounded = value.rounded()
        if rounded >= Double(moneyLimit) { return moneyLimit }
        if rounded <= 0 { return 0 }
        return Int64(rounded)
    }

    private static func simulateReducingBalance(
        remainingPrincipal: Int64,
        monthlyPayment: Int64,
        monthlyRate: Double,
        maxMonths: Int
    ) -> Int? {
        guard remainingPrincipal > 0 else { return 0 }
        guard monthlyPayment > 0 else { return nil }
        var balance = remainingPrincipal
        var months = 0
        while balance > 0 && months < maxMonths {
            let interest = safeInt64(Double(balance) * monthlyRate)
            guard monthlyPayment > interest else {
                // Negative amortization: payment does not cover monthly interest.
                return nil
            }
            let principalPaid = min(balance, monthlyPayment - interest)
            balance -= principalPaid
            months += 1
        }
        return balance == 0 ? months : nil
    }
}

public struct CreditCardStatus: Sendable, Equatable {
    public let creditLimit: Int64?
    public let usedCents: Int64
    public let heldInstallmentsCents: Int64
    public let availableLimitCents: Int64?
    public let nextStatementDate: Date?
    public let nextDueDate: Date?

    public var totalCommittedCents: Int64 {
        Int64(clamping: Int128(usedCents) + Int128(heldInstallmentsCents))
    }

    public var usedFraction: Double {
        guard let limit = creditLimit, limit > 0 else { return 0 }
        return min(1, max(0, Double(usedCents) / Double(limit)))
    }

    public var heldFraction: Double {
        guard let limit = creditLimit, limit > 0 else { return 0 }
        return min(1 - usedFraction, max(0, Double(heldInstallmentsCents) / Double(limit)))
    }
}

public enum CreditCardCalculator {
    public static func status(
        account: Account,
        balanceCents: Int64,
        heldInstallmentsCents: Int64,
        asOf: Date = .now,
        calendar: Calendar = .current
    ) -> CreditCardStatus {
        let usedCents: Int64 = balanceCents < 0 ? Int64(clamping: balanceCents.magnitude) : 0
        let config = account.creditCardConfig
        let limit = config?.creditLimit
        let available = limit.map { Int64(clamping: Int128($0) - Int128(usedCents) - Int128(heldInstallmentsCents)) }
        let nextStmt = config?.statementDay.flatMap { nextMonthlyDate(day: $0, asOf: asOf, calendar: calendar) }
        let nextDue: Date? = {
            guard let rule = config?.dueDateRule else { return nil }
            switch rule {
            case .dayOfMonth(let day):
                return nextMonthlyDate(day: day, asOf: asOf, calendar: calendar)
            case .daysAfterStatement(let days):
                guard let stmtDay = config?.statementDay else { return nil }
                let today = calendar.startOfDay(for: asOf)
                // Check month offsets -3...+1 so due dates up to 60 days after statement (including Dec 31 + 60 = Mar 1 in non-leap years) are never missed.
                var bestDue: Date?
                for offset in -3...1 {
                    guard let shifted = calendar.date(byAdding: .month, value: offset, to: today),
                          let stmt = clampedDate(
                            year: calendar.component(.year, from: shifted),
                            month: calendar.component(.month, from: shifted),
                            day: stmtDay,
                            calendar: calendar
                          ),
                          let due = calendar.date(byAdding: .day, value: days, to: stmt),
                          due >= today else { continue }
                    if bestDue == nil || due < bestDue! {
                        bestDue = due
                    }
                }
                return bestDue
            }
        }()

        return CreditCardStatus(
            creditLimit: limit,
            usedCents: usedCents,
            heldInstallmentsCents: heldInstallmentsCents,
            availableLimitCents: available,
            nextStatementDate: nextStmt,
            nextDueDate: nextDue
        )
    }

    private static func clampedDate(year: Int, month: Int, day: Int, calendar: Calendar) -> Date? {
        var comps = DateComponents(year: year, month: month, day: 1)
        guard let monthStart = calendar.date(from: comps),
              let range = calendar.range(of: .day, in: .month, for: monthStart) else { return nil }
        comps.day = min(day, range.count)
        return calendar.date(from: comps)
    }

    private static func nextMonthlyDate(day: Int, asOf: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: asOf)
        let year = calendar.component(.year, from: today)
        let month = calendar.component(.month, from: today)
        if let candidate = clampedDate(year: year, month: month, day: day, calendar: calendar),
           candidate >= today {
            return candidate
        }
        guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: today) else { return nil }
        return clampedDate(
            year: calendar.component(.year, from: nextMonth),
            month: calendar.component(.month, from: nextMonth),
            day: day,
            calendar: calendar
        )
    }
}
