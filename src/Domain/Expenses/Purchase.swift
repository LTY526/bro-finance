import Foundation

public struct Share: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var amount: Int64
    public var isSettled: Bool

    public init(id: UUID = UUID(), name: String, amount: Int64, isSettled: Bool = false) {
        self.id = id
        self.name = name
        self.amount = amount
        self.isSettled = isSettled
    }
}

public struct Repayment: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let shareID: UUID
    public let accountID: UUID
    public let amount: Int64
    public let date: Date
    public var creditedAmount: Int64?
    public var exchangeRate: Double?

    public init(
        id: UUID = UUID(),
        shareID: UUID,
        accountID: UUID,
        amount: Int64,
        date: Date,
        creditedAmount: Int64? = nil,
        exchangeRate: Double? = nil
    ) {
        self.id = id
        self.shareID = shareID
        self.accountID = accountID
        self.amount = amount
        self.date = date
        self.creditedAmount = creditedAmount
        self.exchangeRate = exchangeRate
    }
}

public struct Purchase: Identifiable, Codable, Sendable, Equatable {
    public static let uncategorizedCategory = "Uncategorized"

    public enum Kind: String, Codable, Sendable, CaseIterable {
        case expense, income, transfer
    }

    public enum SplitMethod: String, Codable, Sendable {
        case equal, custom
    }

    public let id: UUID
    public var kind: Kind
    public var title: String
    public var category: String
    public var tags: [String]
    public var accountID: UUID
    public var destinationAccountID: UUID?
    public var total: Int64
    public var date: Date
    public var shares: [Share]
    public var splitMethod: SplitMethod?
    public internal(set) var repayments: [Repayment]
    public var originalCurrency: String?
    public var originalTotal: Int64?
    public var exchangeRate: Double?
    public var destinationTotal: Int64?
    public var receipts: [ReceiptAttachment]
    public var createdAt: Date?
    public var updatedAt: Date?
    // Identifies the original due day even after the posted date or amount is edited.
    var scheduledOccurrence: String?
    var revision: UUID?

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, category, tags, accountID, destinationAccountID
        case total, date, shares, splitMethod, repayments
        case originalCurrency, originalTotal, exchangeRate, destinationTotal
        case receipts, createdAt, updatedAt, scheduledOccurrence, revision
    }

    public init(id: UUID = UUID(), kind: Kind = .expense, title: String, category: String,
                accountID: UUID, destinationAccountID: UUID? = nil, total: Int64, date: Date,
                shares: [Share] = [], splitMethod: SplitMethod? = nil, repayments: [Repayment] = [],
                originalCurrency: String? = nil, originalTotal: Int64? = nil,
                exchangeRate: Double? = nil, destinationTotal: Int64? = nil, tags: [String] = [],
                receipts: [ReceiptAttachment] = [], createdAt: Date? = nil, updatedAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.category = category
        self.tags = Self.normalizeTags(tags)
        self.accountID = accountID
        self.destinationAccountID = destinationAccountID
        self.total = total
        self.date = date
        self.shares = shares
        self.splitMethod = splitMethod
        self.repayments = repayments
        self.originalCurrency = originalCurrency
        self.originalTotal = originalTotal
        self.exchangeRate = exchangeRate
        self.destinationTotal = destinationTotal
        self.receipts = receipts
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        kind = try container.decode(Kind.self, forKey: .kind)
        title = try container.decode(String.self, forKey: .title)
        category = try container.decode(String.self, forKey: .category)
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        accountID = try container.decode(UUID.self, forKey: .accountID)
        destinationAccountID = try container.decodeIfPresent(UUID.self, forKey: .destinationAccountID)
        total = try container.decode(Int64.self, forKey: .total)
        date = try container.decode(Date.self, forKey: .date)
        shares = try container.decode([Share].self, forKey: .shares)
        splitMethod = try container.decodeIfPresent(SplitMethod.self, forKey: .splitMethod)
        repayments = try container.decode([Repayment].self, forKey: .repayments)
        originalCurrency = try container.decodeIfPresent(String.self, forKey: .originalCurrency)
        originalTotal = try container.decodeIfPresent(Int64.self, forKey: .originalTotal)
        exchangeRate = try container.decodeIfPresent(Double.self, forKey: .exchangeRate)
        destinationTotal = try container.decodeIfPresent(Int64.self, forKey: .destinationTotal)
        receipts = try container.decodeIfPresent([ReceiptAttachment].self, forKey: .receipts) ?? []
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        scheduledOccurrence = try container.decodeIfPresent(String.self, forKey: .scheduledOccurrence)
        revision = try container.decodeIfPresent(UUID.self, forKey: .revision)
    }

    public static func isUncategorizedCategory(_ value: String) -> Bool {
        value.trimmed.caseInsensitiveCompare(uncategorizedCategory) == .orderedSame
    }

    public var isUncategorized: Bool {
        Self.isUncategorizedCategory(category)
    }

    public static func normalizeTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags.compactMap { raw in
            let content = raw.drop { $0 == "#" || $0.isWhitespace }
            let tag = String(content.prefix(32)).trimmed
            guard !tag.isEmpty, seen.insert(tag.folding(options: .caseInsensitive, locale: nil)).inserted else {
                return nil
            }
            return tag
        }
    }

    public static func equalAmounts(total: Int64, count: Int) throws -> [Int64] {
        guard (1...moneyLimit).contains(total), (1...10_000).contains(count), count <= total else {
            throw LedgerError.invalid("Split a positive amount among up to 10,000 people with at least one cent each.")
        }
        let (base, extra) = total.quotientAndRemainder(dividingBy: Int64(count))
        return (0..<count).map { base + ($0 < extra ? 1 : 0) }
    }

    private var friendsTotal: Int128 {
        shares.reduce(0) { $0 + Int128($1.amount) }
    }

    public var personalShare: Int64 {
        switch kind {
        case .expense:
            Int64(clamping: Int128(total) - friendsTotal)
        case .income, .transfer:
            0
        }
    }

    public var repaidTotal: Int64 {
        Int64(clamping: repayments.reduce(Int128(0)) { $0 + Int128($1.amount) })
    }

    public var netCost: Int64 {
        switch kind {
        case .expense:
            max(0, Int64(clamping: Int128(total) - Int128(repaidTotal)))
        case .income, .transfer:
            0
        }
    }

    public var repaymentSurplus: Int64 {
        switch kind {
        case .expense:
            max(0, Int64(clamping: Int128(repaidTotal) - Int128(total)))
        case .income, .transfer:
            0
        }
    }

    public var outstanding: Int64 {
        Int64(clamping: shares.reduce(Int128(0)) { $0 + Int128(remaining(for: $1.id)) })
    }

    public func repaid(for shareID: UUID) -> Int64 {
        Int64(clamping: repayments.lazy.filter { $0.shareID == shareID }
            .reduce(Int128(0)) { $0 + Int128($1.amount) })
    }

    public func remaining(for shareID: UUID) -> Int64 {
        guard let share = shares.first(where: { $0.id == shareID }), !share.isSettled else { return 0 }
        return max(0, Int64(clamping: Int128(share.amount) - Int128(repaid(for: shareID))))
    }

    public func overpaid(for shareID: UUID) -> Int64 {
        guard let share = shares.first(where: { $0.id == shareID }) else { return 0 }
        return max(0, Int64(clamping: Int128(repaid(for: shareID)) - Int128(share.amount)))
    }

    func validate(accounts: Set<UUID>, ids: inout Set<UUID>) throws {
        guard ids.insert(id).inserted, accounts.contains(accountID) else {
            throw LedgerError.invalid("Check the purchase ID and choose an existing paying account.")
        }
        guard !title.trimmed.isEmpty, !category.trimmed.isEmpty, date.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a title, category and valid purchase date.")
        }
        if let createdAt, !createdAt.timeIntervalSinceReferenceDate.isFinite {
            throw LedgerError.invalid("Enter a valid creation timestamp.")
        }
        if let updatedAt, !updatedAt.timeIntervalSinceReferenceDate.isFinite {
            throw LedgerError.invalid("Enter a valid modification timestamp.")
        }
        guard tags == Self.normalizeTags(tags) else {
            throw LedgerError.invalid("Use distinct, nonempty tags of up to 32 characters without a leading #.")
        }
        guard (1...moneyLimit).contains(total), friendsTotal <= total else {
            throw LedgerError.invalid("Enter a positive total that covers all shares and fits the amount limit.")
        }
        if let originalCurrency {
            guard Ledger.supportedCurrencies.contains(originalCurrency) else {
                throw LedgerError.invalid("Choose a supported original currency.")
            }
            guard let originalTotal, (1...moneyLimit).contains(originalTotal) else {
                throw LedgerError.invalid("Enter a positive original amount within the amount limit.")
            }
        } else {
            guard originalTotal == nil else {
                throw LedgerError.invalid("Specify the original currency when setting an original amount.")
            }
        }
        if let exchangeRate {
            guard exchangeRate.isFinite, exchangeRate > 0 else {
                throw LedgerError.invalid("Enter a positive exchange rate.")
            }
        }
        if let destinationTotal {
            guard kind == .transfer, (1...moneyLimit).contains(destinationTotal) else {
                throw LedgerError.invalid("Only transfers can have a positive destination amount within the amount limit.")
            }
        }
        for receipt in receipts {
            try receipt.validate(ids: &ids)
        }
        switch kind {
        case .expense:
            guard destinationAccountID == nil else {
                throw LedgerError.invalid("Only transfers can have a destination account.")
            }
        case .income:
            guard destinationAccountID == nil else {
                throw LedgerError.invalid("Only transfers can have a destination account.")
            }
            guard shares.isEmpty, repayments.isEmpty, splitMethod == nil else {
                throw LedgerError.invalid("Income transactions cannot be split or have repayments.")
            }
            return
        case .transfer:
            guard let destinationAccountID, accounts.contains(destinationAccountID), destinationAccountID != accountID else {
                throw LedgerError.invalid("Choose a different existing destination account for this transfer.")
            }
            guard shares.isEmpty, repayments.isEmpty, splitMethod == nil else {
                throw LedgerError.invalid("Transfers cannot be split or have repayments.")
            }
            return
        }
        if splitMethod == .equal {
            let expected = try Self.equalAmounts(total: total, count: shares.count + 1)
            guard expected.dropFirst().elementsEqual(shares.map(\.amount)) else {
                throw LedgerError.invalid("Recalculate the equal split or choose custom amounts.")
            }
        }
        var names: Set<String> = ["you"]
        var shareIDs = Set<UUID>()
        for share in shares {
            let name = share.name.trimmed.lowercased()
            guard !name.isEmpty, names.insert(name).inserted else {
                throw LedgerError.invalid("Give each friend a distinct name different from You.")
            }
            guard ids.insert(share.id).inserted, (1...total).contains(share.amount) else {
                throw LedgerError.invalid("Each friend needs a separate share with a positive amount.")
            }
            shareIDs.insert(share.id)
        }
        for payment in repayments {
            guard ids.insert(payment.id).inserted, accounts.contains(payment.accountID),
                  payment.date.timeIntervalSinceReferenceDate.isFinite else {
                throw LedgerError.invalid("Check the repayment ID, date and receiving account.")
            }
            guard shareIDs.contains(payment.shareID), (1...moneyLimit).contains(payment.amount) else {
                throw LedgerError.invalid("Choose a friend and enter a positive payment within the amount limit.")
            }
            if let creditedAmount = payment.creditedAmount {
                guard (1...moneyLimit).contains(creditedAmount) else {
                    throw LedgerError.invalid("Enter a positive credited amount within the amount limit.")
                }
            }
            if let exchangeRate = payment.exchangeRate {
                guard exchangeRate.isFinite, exchangeRate > 0 else {
                    throw LedgerError.invalid("Enter a positive exchange rate.")
                }
            }
        }
    }
}
