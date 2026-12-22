import Domain
import Foundation

public struct OverspendAccountShortfall: Identifiable, Sendable, Equatable {
    public let accountID: UUID
    public let accountName: String
    public let currencyCode: String
    public let balanceBefore: Int64
    public let balanceAfter: Int64
    public let reservedCents: Int64
    public let shortfallCents: Int64

    public var id: UUID { accountID }

    public init(
        accountID: UUID,
        accountName: String,
        currencyCode: String,
        balanceBefore: Int64,
        balanceAfter: Int64,
        reservedCents: Int64,
        shortfallCents: Int64
    ) {
        self.accountID = accountID
        self.accountName = accountName
        self.currencyCode = currencyCode
        self.balanceBefore = balanceBefore
        self.balanceAfter = balanceAfter
        self.reservedCents = reservedCents
        self.shortfallCents = shortfallCents
    }
}

public extension Ledger {
    func availableBalance(for accountID: UUID) -> Int64 {
        Int64(clamping: Int128(balance(for: accountID)) - Int128(reservedAmount(for: accountID)))
    }

    func projectedBalanceAfterSaving(_ purchase: Purchase, for accountID: UUID) -> Int64 {
        var delta: Int128 = 0
        if let existing = purchases.first(where: { $0.id == purchase.id }) {
            delta -= cashFlowContribution(of: existing, for: accountID)
        }
        delta += cashFlowContribution(of: purchase, for: accountID)
        return Int64(clamping: Int128(balance(for: accountID)) + delta)
    }

    func projectedAvailableAfterSaving(_ purchase: Purchase, accountID: UUID) -> Int64 {
        let projectedBalance = projectedBalanceAfterSaving(purchase, for: accountID)
        return Int64(clamping: Int128(projectedBalance) - Int128(reservedAmount(for: accountID)))
    }

    func overspendShortfalls(saving purchase: Purchase) -> [OverspendAccountShortfall] {
        var affectedIDs: [UUID] = []
        func appendUnique(_ id: UUID?) {
            guard let id, !affectedIDs.contains(id) else { return }
            affectedIDs.append(id)
        }

        appendUnique(purchase.accountID)
        appendUnique(purchase.destinationAccountID)
        if let existing = purchases.first(where: { $0.id == purchase.id }) {
            appendUnique(existing.accountID)
            appendUnique(existing.destinationAccountID)
        }

        var shortfalls: [OverspendAccountShortfall] = []
        for accountID in affectedIDs {
            let reserved = reservedAmount(for: accountID)
            guard reserved > 0 else { continue }
            let balanceBefore = balance(for: accountID)
            let balanceAfter = projectedBalanceAfterSaving(purchase, for: accountID)
            let allowedReserve = max(Int128(0), Int128(balanceAfter))
            guard Int128(reserved) > allowedReserve else { continue }
            let shortfall = Int64(clamping: Int128(reserved) - allowedReserve)
            let account = accounts.first(where: { $0.id == accountID })
            shortfalls.append(OverspendAccountShortfall(
                accountID: accountID,
                accountName: account?.name ?? "Unknown account",
                currencyCode: account?.currencyCode ?? currencyCode,
                balanceBefore: balanceBefore,
                balanceAfter: balanceAfter,
                reservedCents: reserved,
                shortfallCents: shortfall
            ))
        }
        return shortfalls
    }

    func goalMovements(in month: Date, calendar: Calendar = .current) -> [GoalMovement] {
        let interval = monthInterval(containing: month, calendar: calendar)
        return goalMovements(for: nil).filter { movement in
            movement.date >= interval.start && movement.date < interval.end
        }
    }

    private func cashFlowContribution(of purchase: Purchase, for accountID: UUID) -> Int128 {
        var contribution: Int128 = 0
        switch purchase.kind {
        case .expense:
            if purchase.accountID == accountID { contribution -= Int128(purchase.total) }
            for payment in purchase.repayments where payment.accountID == accountID {
                contribution += Int128(payment.creditedAmount ?? payment.amount)
            }
        case .income:
            if purchase.accountID == accountID { contribution += Int128(purchase.total) }
        case .transfer:
            if purchase.accountID == accountID { contribution -= Int128(purchase.total) }
            if purchase.destinationAccountID == accountID {
                contribution += Int128(purchase.destinationTotal ?? purchase.total)
            }
        }
        return contribution
    }
}

public extension LedgerSession {
    func saveSavingsGoal(_ goal: SavingsGoal) throws {
        try commit(audit: { _, _, _ in
            AuditEntry(
                action: .goalSaved,
                entityKind: "goal",
                entityID: goal.id,
                summary: "Saved savings goal \(goal.name) (\(AuditEntry.formatCents(goal.targetCents, currency: goal.currencyCode)))",
                redactedSummary: "Saved savings goal \(goal.name)",
                changedFields: ["savingsGoals"]
            )
        }) { try $0.saveSavingsGoal(goal) }
    }

    func deleteSavingsGoal(id: UUID) throws {
        try commit(audit: { before, _, _ in
            let name = before.savingsGoals.first(where: { $0.id == id })?.name ?? "Savings goal"
            return AuditEntry(action: .goalDeleted, entityKind: "goal", entityID: id, summary: "Deleted savings goal \(name)", changedFields: ["savingsGoals"])
        }) { try $0.deleteSavingsGoal(id: id) }
    }

    @discardableResult
    func topUpSavingsGoal(
        goalID: UUID,
        accountID: UUID,
        amount: Int64,
        date: Date = .now,
        note: String = ""
    ) throws -> GoalEvent {
        try commit(audit: { _, after, _ in
            let goal = after.savingsGoals.first(where: { $0.id == goalID })
            let name = goal?.name ?? "Savings goal"
            let currency = goal?.currencyCode ?? after.currencyCode
            return AuditEntry(
                action: .goalMoved,
                entityKind: "goal",
                entityID: goalID,
                summary: "Topped up \(name) (\(AuditEntry.formatCents(amount, currency: currency)))",
                redactedSummary: "Topped up \(name)",
                changedFields: ["savingsGoals"]
            )
        }) {
            try $0.topUpSavingsGoal(goalID: goalID, accountID: accountID, amount: amount, date: date, note: note)
        }
    }

    @discardableResult
    func withdrawFromSavingsGoal(
        goalID: UUID,
        accountID: UUID,
        amount: Int64,
        date: Date = .now,
        note: String = ""
    ) throws -> GoalEvent {
        try commit(audit: { _, after, _ in
            let goal = after.savingsGoals.first(where: { $0.id == goalID })
            let name = goal?.name ?? "Savings goal"
            let currency = goal?.currencyCode ?? after.currencyCode
            return AuditEntry(
                action: .goalMoved,
                entityKind: "goal",
                entityID: goalID,
                summary: "Withdrew from \(name) (\(AuditEntry.formatCents(amount, currency: currency)))",
                redactedSummary: "Withdrew from \(name)",
                changedFields: ["savingsGoals"]
            )
        }) {
            try $0.withdrawFromSavingsGoal(goalID: goalID, accountID: accountID, amount: amount, date: date, note: note)
        }
    }

    func deleteGoalMovement(goalID: UUID, eventID: UUID) throws {
        try commit(audit: { _, after, _ in
            let name = after.savingsGoals.first(where: { $0.id == goalID })?.name ?? "Savings goal"
            return AuditEntry(action: .goalMoved, entityKind: "goal", entityID: goalID, summary: "Deleted movement on \(name)", changedFields: ["savingsGoals"])
        }) { try $0.deleteGoalMovement(goalID: goalID, eventID: eventID) }
    }

    func closeSavingsGoalToRespectiveAccounts(
        id: UUID,
        status: GoalStatus? = nil,
        date: Date = .now
    ) throws {
        try commit(audit: { _, after, _ in
            let name = after.savingsGoals.first(where: { $0.id == id })?.name ?? "Savings goal"
            return AuditEntry(action: .goalMoved, entityKind: "goal", entityID: id, summary: "Closed savings goal \(name)", changedFields: ["savingsGoals"])
        }) {
            try $0.closeSavingsGoalToRespectiveAccounts(id: id, status: status, date: date)
        }
    }

    @discardableResult
    func closeSavingsGoalToSingleAccount(
        id: UUID,
        destinationAccountID: UUID,
        status: GoalStatus? = nil,
        date: Date = .now
    ) throws -> [Purchase] {
        try commit(audit: { _, after, _ in
            let name = after.savingsGoals.first(where: { $0.id == id })?.name ?? "Savings goal"
            return AuditEntry(action: .goalMoved, entityKind: "goal", entityID: id, summary: "Closed and consolidated savings goal \(name)", changedFields: ["savingsGoals", "purchases"])
        }) {
            try $0.closeSavingsGoalToSingleAccount(
                id: id,
                destinationAccountID: destinationAccountID,
                status: status,
                date: date
            )
        }
    }

    func releaseReservesAndSavePurchase(
        _ purchase: Purchase,
        accountID: UUID,
        releases: [(goalID: UUID, amount: Int64)],
        date: Date = .now
    ) throws {
        try commit(audit: { before, after, _ in
            let currency = after.currency(for: purchase.accountID)
            let isUpdate = before.purchases.contains(where: { $0.id == purchase.id })
            return AuditEntry(
                action: isUpdate ? .purchaseUpdated : .purchaseCreated,
                entityKind: "purchase",
                entityID: purchase.id,
                summary: "Saved \(purchase.title) with pot release (\(AuditEntry.formatCents(purchase.total, currency: currency)))",
                redactedSummary: "Saved \(purchase.title) with pot release",
                changedFields: ["purchases", "savingsGoals"]
            )
        }) {
            try $0.releaseReservesAndSavePurchase(purchase, accountID: accountID, releases: releases, date: date)
        }
    }

    func releaseReservesAndSavePurchase(
        _ purchase: Purchase,
        releases: [(goalID: UUID, accountID: UUID, amount: Int64)],
        date: Date = .now
    ) throws {
        try commit(audit: { before, after, _ in
            let currency = after.currency(for: purchase.accountID)
            let isUpdate = before.purchases.contains(where: { $0.id == purchase.id })
            return AuditEntry(
                action: isUpdate ? .purchaseUpdated : .purchaseCreated,
                entityKind: "purchase",
                entityID: purchase.id,
                summary: "Saved \(purchase.title) with pot release (\(AuditEntry.formatCents(purchase.total, currency: currency)))",
                redactedSummary: "Saved \(purchase.title) with pot release",
                changedFields: ["purchases", "savingsGoals"]
            )
        }) {
            try $0.releaseReservesAndSavePurchase(purchase, releases: releases, date: date)
        }
    }

    @discardableResult
    func releaseReservesAndPostDueOccurrence(
        scheduleID: UUID,
        occurrenceDate: Date,
        overrideAmount: Int64? = nil,
        overrideDestinationAmount: Int64? = nil,
        overrideDate: Date? = nil,
        releases: [(goalID: UUID, accountID: UUID, amount: Int64)],
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> Purchase {
        try commit(audit: { _, after, purchase in
            let currency = after.currency(for: purchase.accountID)
            return AuditEntry(
                action: .schedulePosted,
                entityKind: "purchase",
                entityID: purchase.id,
                summary: "Posted scheduled \(purchase.title) with pot release (\(AuditEntry.formatCents(purchase.total, currency: currency)))",
                redactedSummary: "Posted scheduled \(purchase.title) with pot release",
                changedFields: ["purchases", "schedules", "savingsGoals"]
            )
        }) {
            try $0.releaseReservesAndPostDueOccurrence(
                scheduleID: scheduleID,
                occurrenceDate: occurrenceDate,
                overrideAmount: overrideAmount,
                overrideDestinationAmount: overrideDestinationAmount,
                overrideDate: overrideDate,
                releases: releases,
                date: date,
                calendar: calendar
            )
        }
    }
}
