import Foundation

public struct InvestmentValuation: Identifiable, Codable, Sendable, Equatable {
    public static let allowedValues: ClosedRange<Int64> = 0...moneyLimit

    public let id: UUID
    public var accountID: UUID
    public var valueCents: Int64
    public var date: Date
    public var note: String
    public var createdAt: Date
    var revision: UUID?

    public init(
        id: UUID = UUID(),
        accountID: UUID,
        valueCents: Int64,
        date: Date,
        note: String = "",
        createdAt: Date = .now
    ) {
        self.id = id
        self.accountID = accountID
        self.valueCents = valueCents
        self.date = date
        self.note = note
        self.createdAt = createdAt
    }

    func validate(accountKinds: [UUID: AccountKind], ids: inout Set<UUID>) throws {
        guard ids.insert(id).inserted else {
            throw LedgerError.staleEdit
        }
        guard let kind = accountKinds[accountID] else {
            throw LedgerError.unknownAccount
        }
        guard kind == .investment else {
            throw LedgerError.invalid("Valuations can only be recorded on investment accounts.")
        }
        guard Self.allowedValues.contains(valueCents) else {
            throw LedgerError.invalid("Enter a valuation between zero and the amount limit.")
        }
        guard date.timeIntervalSinceReferenceDate.isFinite,
              createdAt.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid valuation date.")
        }
    }
}
