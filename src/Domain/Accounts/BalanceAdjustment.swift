import Foundation

public struct BalanceAdjustment: Identifiable, Codable, Sendable, Equatable {
    public enum Reason: String, Codable, Sendable, CaseIterable {
        case loanSync
    }

    public let id: UUID
    public var accountID: UUID
    public var date: Date
    public var deltaCents: Int64
    public var reason: Reason
    public var note: String?
    public var createdAt: Date
    var revision: UUID?

    private enum CodingKeys: String, CodingKey {
        case id, accountID, date, deltaCents, reason, note, createdAt, revision
    }

    public init(
        id: UUID = UUID(),
        accountID: UUID,
        date: Date,
        deltaCents: Int64,
        reason: Reason = .loanSync,
        note: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.accountID = accountID
        self.date = date
        self.deltaCents = deltaCents
        self.reason = reason
        self.note = note?.trimmed.isEmpty == true ? nil : note?.trimmed
        self.createdAt = createdAt
    }

    func validate(accountKinds: [UUID: AccountKind], ids: inout Set<UUID>) throws {
        guard ids.insert(id).inserted else {
            throw LedgerError.invalid("Duplicate balance adjustment ID.")
        }
        guard let kind = accountKinds[accountID] else {
            throw LedgerError.invalid("Balance adjustments must reference an existing account.")
        }
        guard kind == .loan else {
            throw LedgerError.invalid("Balance adjustments only apply to loan accounts.")
        }
        guard date.timeIntervalSinceReferenceDate.isFinite,
              createdAt.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid balance adjustment date.")
        }
        guard deltaCents != 0, (-moneyLimit...moneyLimit).contains(deltaCents) else {
            throw LedgerError.invalid("Balance adjustment amount must be non-zero and within the supported range.")
        }
    }
}
