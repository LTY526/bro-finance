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
    public var institution: String? {
        didSet { institution = Self.normalized(institution) }
    }
    public var last4: String? {
        didSet { last4 = Self.normalized(last4) }
    }
    var revision: UUID?

    public init(
        id: UUID = UUID(),
        name: String,
        kind: AccountKind,
        openingBalance: Int64 = 0,
        currencyCode: String = "USD",
        isDeleted: Bool = false,
        isArchived: Bool = false,
        institution: String? = nil,
        last4: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.openingBalance = openingBalance
        self.currencyCode = currencyCode
        self.isDeleted = isDeleted
        self.isArchived = isArchived
        self.institution = Self.normalized(institution)
        self.last4 = Self.normalized(last4)
    }

    private static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmed, !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
