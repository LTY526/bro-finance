import Domain
import Foundation

public extension Ledger {
    func balance(for accountID: UUID) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        var total = Int128(cashFlowBalance(for: accountID))
        if account.kind == .investment {
            for item in resolvedInvestmentValuations(for: accountID) {
                total += Int128(item.gainCents)
            }
        }
        if account.kind == .loan, let accrual = loanAccrualState(for: accountID) {
            total -= Int128(accrual.totalCapitalizedInterestCents) + Int128(accrual.unbilledInterestCents)
        }
        return Int64(clamping: total)
    }

    /// Reconstructs the exact balance for `accountID` as of `date` (inclusive),
    /// anchoring `openingBalance` at `effectiveStart = min(openedAt ?? .distantPast, earliestActivity ?? .distantFuture)`.
    func balance(for accountID: UUID, asOf date: Date, calendar: Calendar = .current) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        let start = effectiveStartDate(for: account)
        guard date >= start else { return 0 }

        var total = Int128(account.openingBalance)
        for purchase in purchases {
            switch purchase.kind {
            case .expense:
                if purchase.accountID == accountID && purchase.date <= date {
                    total -= Int128(purchase.total)
                }
                for payment in purchase.repayments where payment.accountID == accountID && payment.date <= date {
                    total += Int128(payment.creditedAmount ?? payment.amount)
                }
            case .income:
                if purchase.accountID == accountID && purchase.date <= date {
                    total += Int128(purchase.total)
                }
            case .transfer:
                if purchase.accountID == accountID && purchase.date <= date {
                    total -= Int128(purchase.total)
                }
                if purchase.destinationAccountID == accountID && purchase.date <= date {
                    total += Int128(purchase.destinationTotal ?? purchase.total)
                }
            }
        }
        for adjustment in balanceAdjustments where adjustment.accountID == accountID && adjustment.date <= date {
            total += Int128(adjustment.deltaCents)
        }
        if account.kind == .investment {
            for item in resolvedInvestmentValuations(for: accountID) where item.valuation.date <= date {
                total += Int128(item.gainCents)
            }
        }
        if account.kind == .loan, let accrual = loanAccrualState(for: accountID, asOf: date, calendar: calendar) {
            total -= Int128(accrual.totalCapitalizedInterestCents) + Int128(accrual.unbilledInterestCents)
        }
        return Int64(clamping: total)
    }

    /// Reconstructs the exact savings goal reserved amount for `accountID` as of `date` (inclusive)
    /// by forward-replaying `GoalEvent`s (including `releasedAllocations` on closed goals).
    func reservedAmount(for accountID: UUID, asOf date: Date) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        let start = effectiveStartDate(for: account)
        var totalReserved: Int128 = 0

        for goal in savingsGoals {
            var eventsForAccount: [(date: Date, id: String, delta: Int128)] = []
            var eventNet: Int128 = 0
            for event in goal.events {
                switch event.kind {
                case .topUp:
                    if event.accountID == accountID {
                        let d = Int128(event.amount)
                        eventsForAccount.append((event.date, event.id.uuidString, d))
                        eventNet += d
                    }
                case .withdraw:
                    if event.accountID == accountID {
                        let d = -Int128(event.amount)
                        eventsForAccount.append((event.date, event.id.uuidString, d))
                        eventNet += d
                    }
                case .closeRelease, .closeConsolidate:
                    for released in event.releasedAllocations where released.accountID == accountID {
                        let d = -Int128(released.reservedCents)
                        eventsForAccount.append((event.date, event.id.uuidString, d))
                        eventNet += d
                    }
                }
            }

            var running: Int128 = 0
            if goal.status == .active {
                let live = Int128(goal.reservedCents(for: accountID))
                let implicitInitial = live - eventNet
                if implicitInitial != 0 && date >= start {
                    running += implicitInitial
                }
            }

            eventsForAccount.sort { ($0.date, $0.id) < ($1.date, $1.id) }
            for item in eventsForAccount where item.date <= date {
                running += item.delta
            }
            if running > 0 {
                totalReserved += running
            }
        }

        return Int64(clamping: totalReserved)
    }

    func earliestActivityDate(for accountID: UUID) -> Date? {
        var earliest: Date?
        func consider(_ date: Date) {
            if let current = earliest {
                if date < current { earliest = date }
            } else {
                earliest = date
            }
        }

        for purchase in purchases {
            if purchase.accountID == accountID || purchase.destinationAccountID == accountID {
                consider(purchase.date)
            }
            for payment in purchase.repayments where payment.accountID == accountID {
                consider(payment.date)
            }
        }
        for valuation in investmentValuations where valuation.accountID == accountID {
            consider(valuation.date)
        }
        for adjustment in balanceAdjustments where adjustment.accountID == accountID {
            consider(adjustment.date)
        }
        for goal in savingsGoals {
            for event in goal.events {
                if event.accountID == accountID
                    || event.releasedAllocations.contains(where: { $0.accountID == accountID }) {
                    consider(event.date)
                }
            }
        }
        return earliest
    }

    func effectiveStartDate(for account: Account) -> Date {
        let opened = account.openedAt ?? .distantPast
        let earliest = earliestActivityDate(for: account.id) ?? .distantFuture
        return min(opened, earliest)
    }
}
