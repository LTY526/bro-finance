import Foundation

public enum GoalStatus: String, CaseIterable, Codable, Sendable, Equatable {
    case active
    case completed
    case cancelled
}

public struct GoalAllocation: Identifiable, Codable, Sendable, Equatable {
    public let accountID: UUID
    public var reservedCents: Int64

    public var id: UUID { accountID }

    public init(accountID: UUID, reservedCents: Int64) {
        self.accountID = accountID
        self.reservedCents = reservedCents
    }
}

public struct GoalEvent: Identifiable, Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable, Equatable {
        case topUp
        case withdraw
        case closeRelease
        case closeConsolidate
    }

    public let id: UUID
    public let kind: Kind
    public let accountID: UUID?
    public let amount: Int64
    public let date: Date
    public var note: String
    public var releasedAllocations: [GoalAllocation]

    public init(
        id: UUID = UUID(),
        kind: Kind,
        accountID: UUID?,
        amount: Int64,
        date: Date = .now,
        note: String = "",
        releasedAllocations: [GoalAllocation] = []
    ) {
        self.id = id
        self.kind = kind
        self.accountID = accountID
        self.amount = amount
        self.date = date
        self.note = note
        self.releasedAllocations = releasedAllocations
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, accountID, amount, date, note, releasedAllocations
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(Kind.self, forKey: .kind)
        accountID = try container.decodeIfPresent(UUID.self, forKey: .accountID)
        amount = try container.decode(Int64.self, forKey: .amount)
        date = try container.decode(Date.self, forKey: .date)
        note = try container.decodeIfPresent(String.self, forKey: .note) ?? ""
        releasedAllocations = try container.decodeIfPresent([GoalAllocation].self, forKey: .releasedAllocations) ?? []
    }
}

public enum GoalMovementKind: String, Codable, Sendable, Equatable {
    case goalReserve
    case goalRelease
}

public struct GoalMovement: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let goalID: UUID
    public let goalName: String
    public let goalIcon: String
    public let goalColorName: String
    public let isGoalActive: Bool
    public let accountID: UUID
    public let accountName: String
    public let currencyCode: String
    public let kind: GoalMovementKind
    public let amount: Int64
    public let date: Date
    public let note: String

    public init(
        id: UUID,
        goalID: UUID,
        goalName: String,
        goalIcon: String,
        goalColorName: String,
        isGoalActive: Bool,
        accountID: UUID,
        accountName: String,
        currencyCode: String,
        kind: GoalMovementKind,
        amount: Int64,
        date: Date,
        note: String
    ) {
        self.id = id
        self.goalID = goalID
        self.goalName = goalName
        self.goalIcon = goalIcon
        self.goalColorName = goalColorName
        self.isGoalActive = isGoalActive
        self.accountID = accountID
        self.accountName = accountName
        self.currencyCode = currencyCode
        self.kind = kind
        self.amount = amount
        self.date = date
        self.note = note
    }

    public var routeTitle: String {
        switch kind {
        case .goalReserve: "\(accountName) → \(goalName)"
        case .goalRelease: "\(goalName) → \(accountName)"
        }
    }
}

public struct SavingsGoal: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var icon: String
    public var colorName: String
    public var currencyCode: String
    public var targetCents: Int64
    public var targetDate: Date?
    public var status: GoalStatus
    public var closedAt: Date?
    public var closedSummary: String?
    public var finalSavedCents: Int64
    public var allocations: [GoalAllocation]
    public var events: [GoalEvent]
    var revision: UUID?

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String = "target",
        colorName: String = "evergreen",
        currencyCode: String = "USD",
        targetCents: Int64,
        targetDate: Date? = nil,
        status: GoalStatus = .active,
        closedAt: Date? = nil,
        closedSummary: String? = nil,
        finalSavedCents: Int64 = 0,
        allocations: [GoalAllocation] = [],
        events: [GoalEvent] = []
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.colorName = colorName
        self.currencyCode = currencyCode
        self.targetCents = targetCents
        self.targetDate = targetDate
        self.status = status
        self.closedAt = closedAt
        self.closedSummary = closedSummary
        self.finalSavedCents = finalSavedCents
        self.allocations = allocations
        self.events = events
    }

    public var isActive: Bool { status == .active }

    public var savedCents: Int64 {
        guard status == .active else { return finalSavedCents }
        return Int64(clamping: allocations.reduce(Int128(0)) { $0 + Int128($1.reservedCents) })
    }

    public var progress: Double {
        guard targetCents > 0 else { return 0 }
        return Double(savedCents) / Double(targetCents)
    }

    public var clampedProgress: Double {
        min(1.0, max(0.0, progress))
    }

    public var isGoalReached: Bool {
        savedCents >= targetCents
    }

    public var remainingCents: Int64 {
        max(0, Int64(clamping: Int128(targetCents) - Int128(savedCents)))
    }

    public var excessCents: Int64 {
        max(0, Int64(clamping: Int128(savedCents) - Int128(targetCents)))
    }

    public func reservedCents(for accountID: UUID) -> Int64 {
        guard status == .active else { return 0 }
        return allocations.first(where: { $0.accountID == accountID })?.reservedCents ?? 0
    }

    public func validate() throws {
        guard !name.trimmed.isEmpty else {
            throw LedgerError.invalid("Enter a name for this savings goal.")
        }
        guard !icon.trimmed.isEmpty, !colorName.trimmed.isEmpty else {
            throw LedgerError.invalid("Choose an icon and color for this savings goal.")
        }
        guard Ledger.supportedCurrencies.contains(currencyCode) else {
            throw LedgerError.invalid("Choose a supported currency for this savings goal.")
        }
        guard (1...moneyLimit).contains(targetCents) else {
            throw LedgerError.invalid("Enter a positive target amount within the supported limit.")
        }
        guard (0...moneyLimit).contains(finalSavedCents) else {
            throw LedgerError.invalid("Check the saved amount for this savings goal.")
        }
        if let targetDate, !targetDate.timeIntervalSinceReferenceDate.isFinite {
            throw LedgerError.invalid("Enter a valid target date for this savings goal.")
        }
        if let closedAt, !closedAt.timeIntervalSinceReferenceDate.isFinite {
            throw LedgerError.invalid("Enter a valid close date for this savings goal.")
        }
        if status != .active {
            guard allocations.isEmpty else {
                throw LedgerError.invalid("Closed savings goals cannot keep active allocations.")
            }
        }
        var allocationAccounts = Set<UUID>()
        var allocationSum: Int128 = 0
        for allocation in allocations {
            guard allocationAccounts.insert(allocation.accountID).inserted else {
                throw LedgerError.invalid("Each funding account can only appear once per savings goal.")
            }
            guard (1...moneyLimit).contains(allocation.reservedCents) else {
                throw LedgerError.invalid("Savings goal allocations must have positive amounts within the supported limit.")
            }
            allocationSum += Int128(allocation.reservedCents)
        }
        guard allocationSum <= Int128(moneyLimit) else {
            throw LedgerError.invalid("Total reserved amount in this savings goal exceeds the supported limit.")
        }
        var eventIDs = Set<UUID>()
        for event in events {
            guard eventIDs.insert(event.id).inserted else {
                throw LedgerError.invalid("Each savings goal event needs a unique ID.")
            }
            guard event.date.timeIntervalSinceReferenceDate.isFinite else {
                throw LedgerError.invalid("Each savings goal event needs a valid date.")
            }
            switch event.kind {
            case .topUp, .withdraw:
                guard event.accountID != nil else {
                    throw LedgerError.invalid("Savings goal movements must reference an account.")
                }
                guard (1...moneyLimit).contains(event.amount) else {
                    throw LedgerError.invalid("Savings goal movement amounts must be positive and within the supported limit.")
                }
                guard event.releasedAllocations.isEmpty else {
                    throw LedgerError.invalid("Only close events can carry released allocations.")
                }
            case .closeRelease, .closeConsolidate:
                if event.kind == .closeConsolidate {
                    guard event.accountID != nil else {
                        throw LedgerError.invalid("Consolidated goal closes must specify a destination account.")
                    }
                }
                guard (0...moneyLimit).contains(event.amount) else {
                    throw LedgerError.invalid("Savings goal close amount must be within the supported limit.")
                }
                var releasedAccounts = Set<UUID>()
                for released in event.releasedAllocations {
                    guard releasedAccounts.insert(released.accountID).inserted else {
                        throw LedgerError.invalid("Released allocations cannot contain duplicate accounts.")
                    }
                    guard (1...moneyLimit).contains(released.reservedCents) else {
                        throw LedgerError.invalid("Released allocations must have positive amounts within the supported limit.")
                    }
                }
            }
        }
    }

    func validate(
        activeLiquidAccounts: [UUID: Account],
        allAccounts: [UUID: Account],
        ids: inout Set<UUID>
    ) throws {
        guard ids.insert(id).inserted else {
            throw LedgerError.invalid("Each savings goal needs a unique ID.")
        }
        try validate()
        for allocation in allocations {
            guard let account = activeLiquidAccounts[allocation.accountID],
                  account.currencyCode == currencyCode else {
                throw LedgerError.invalid("Savings goal allocations must use active liquid accounts in \(currencyCode).")
            }
        }
        for event in events {
            guard ids.insert(event.id).inserted else {
                throw LedgerError.invalid("Each savings goal event needs a unique ID.")
            }
            if let eventAccountID = event.accountID {
                guard allAccounts[eventAccountID] != nil else {
                    throw LedgerError.invalid("Savings goal event references an unknown account.")
                }
            }
            for released in event.releasedAllocations {
                guard allAccounts[released.accountID] != nil else {
                    throw LedgerError.invalid("Savings goal release references an unknown account.")
                }
            }
        }
    }
}
