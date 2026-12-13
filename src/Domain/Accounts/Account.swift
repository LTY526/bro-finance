import Foundation

public enum AccountKind: String, CaseIterable, Codable, Sendable, Equatable {
    case bank, wallet, cash, creditCard
}

public struct Account: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var kind: AccountKind
    public var openingBalance: Int64
    var revision: UUID?

    public init(id: UUID = UUID(), name: String, kind: AccountKind, openingBalance: Int64 = 0) {
        self.id = id
        self.name = name
        self.kind = kind
        self.openingBalance = openingBalance
    }
}
