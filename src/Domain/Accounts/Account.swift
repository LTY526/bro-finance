import Foundation

public enum AccountKind: String, CaseIterable, Codable, Sendable, Equatable {
    case bank, wallet, cash, savings, investment, creditCard, loan

    public var isLiability: Bool { self == .creditCard || self == .loan }

    public var isLiquid: Bool {
        switch self {
        case .bank, .wallet, .cash, .savings: true
        case .investment, .creditCard, .loan: false
        }
    }
}

public struct Account: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var kind: AccountKind
    public var openingBalance: Int64
    public var currencyCode: String
    public var isDeleted: Bool
    public var isArchived: Bool
    public var displayAtShortcut: Bool
    public var institution: String? {
        didSet { institution = Self.normalized(institution) }
    }
    public var last4: String? {
        didSet { last4 = Self.normalized(last4) }
    }
    public var openedAt: Date?
    var revision: UUID?

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, openingBalance, currencyCode, isDeleted, isArchived, displayAtShortcut
        case institution, last4, openedAt, revision
    }

    public init(
        id: UUID = UUID(),
        name: String,
        kind: AccountKind,
        openingBalance: Int64 = 0,
        currencyCode: String = "USD",
        isDeleted: Bool = false,
        isArchived: Bool = false,
        displayAtShortcut: Bool = true,
        institution: String? = nil,
        last4: String? = nil,
        openedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.openingBalance = openingBalance
        self.currencyCode = currencyCode
        self.isDeleted = isDeleted
        self.isArchived = isArchived
        self.displayAtShortcut = displayAtShortcut
        self.institution = Self.normalized(institution)
        self.last4 = Self.normalized(last4)
        self.openedAt = openedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(AccountKind.self, forKey: .kind)
        openingBalance = try container.decode(Int64.self, forKey: .openingBalance)
        currencyCode = try container.decode(String.self, forKey: .currencyCode)
        isDeleted = try container.decodeIfPresent(Bool.self, forKey: .isDeleted) ?? false
        isArchived = try container.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        displayAtShortcut = try container.decodeIfPresent(Bool.self, forKey: .displayAtShortcut) ?? true
        institution = Self.normalized(try container.decodeIfPresent(String.self, forKey: .institution))
        last4 = Self.normalized(try container.decodeIfPresent(String.self, forKey: .last4))
        openedAt = try container.decodeIfPresent(Date.self, forKey: .openedAt)
        revision = try container.decodeIfPresent(UUID.self, forKey: .revision)
    }

    private static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmed, !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
