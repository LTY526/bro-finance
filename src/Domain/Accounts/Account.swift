import Foundation

public enum AccountKind: String, CaseIterable, Codable, Sendable, Equatable {
    case bank, wallet, cash, creditCard
}

public struct Account: Identifiable, Codable, Sendable, Equatable {
    private enum CodingKeys: String, CodingKey {
        case id, name, kind, openingBalance, currencyCode, isDeleted, revision
    }

    public let id: UUID
    public var name: String
    public var kind: AccountKind
    public var openingBalance: Int64
    public var currencyCode: String
    public var isDeleted: Bool
    var revision: UUID?

    public init(
        id: UUID = UUID(),
        name: String,
        kind: AccountKind,
        openingBalance: Int64 = 0,
        currencyCode: String = "USD",
        isDeleted: Bool = false
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.openingBalance = openingBalance
        self.currencyCode = currencyCode
        self.isDeleted = isDeleted
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(AccountKind.self, forKey: .kind)
        openingBalance = try container.decode(Int64.self, forKey: .openingBalance)
        currencyCode = try container.decodeIfPresent(String.self, forKey: .currencyCode) ?? "USD"
        isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
        revision = try container.decodeIfPresent(UUID.self, forKey: .revision)
    }
}
