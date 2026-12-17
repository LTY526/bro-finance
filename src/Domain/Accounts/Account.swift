import Foundation

public enum AccountKind: String, CaseIterable, Codable, Sendable, Equatable {
    case bank, wallet, cash, savings, investment, creditCard, loan

    public static let defaultGroupOrder: [AccountKind] = [
        .cash, .bank, .wallet, .savings, .investment, .creditCard, .loan
    ]

    public var isLiability: Bool { self == .creditCard || self == .loan }

    public var isLiquid: Bool {
        switch self {
        case .bank, .wallet, .cash, .savings: true
        case .investment, .creditCard, .loan: false
        }
    }

    public var supportsTransferAsExpense: Bool {
        switch self {
        case .loan, .savings, .investment: true
        case .bank, .wallet, .cash, .creditCard: false
        }
    }

    public var defaultTransferExpenseCategory: String {
        switch self {
        case .loan: "Bills"
        case .savings, .investment: "Other"
        default: "Other"
        }
    }
}

public enum CreditCardDueDateRule: Codable, Sendable, Equatable {
    case dayOfMonth(Int)
    case daysAfterStatement(Int)

    public func validate() throws {
        switch self {
        case .dayOfMonth(let day):
            guard (1...31).contains(day) else {
                throw LedgerError.invalid("Choose a credit card due day between 1 and 31.")
            }
        case .daysAfterStatement(let days):
            guard (1...60).contains(days) else {
                throw LedgerError.invalid("Choose between 1 and 60 days after statement.")
            }
        }
    }
}

public struct CreditCardConfig: Codable, Sendable, Equatable {
    public var creditLimit: Int64?
    public var statementDay: Int?
    public var dueDateRule: CreditCardDueDateRule?

    public init(
        creditLimit: Int64? = nil,
        statementDay: Int? = nil,
        dueDateRule: CreditCardDueDateRule? = nil
    ) {
        self.creditLimit = creditLimit
        self.statementDay = statementDay
        self.dueDateRule = dueDateRule
    }

    public var isEmpty: Bool {
        creditLimit == nil && statementDay == nil && dueDateRule == nil
    }

    public func validate() throws {
        if let creditLimit {
            guard (1...moneyLimit).contains(creditLimit) else {
                throw LedgerError.invalid("Enter a positive credit limit within the supported range.")
            }
        }
        if let statementDay {
            guard (1...31).contains(statementDay) else {
                throw LedgerError.invalid("Choose a statement day between 1 and 31.")
            }
        }
        if let dueDateRule {
            try dueDateRule.validate()
            if case .daysAfterStatement = dueDateRule, statementDay == nil {
                throw LedgerError.invalid("Set a statement day when using days after statement for due date.")
            }
        }
    }
}

public enum LoanInterestMethod: String, CaseIterable, Codable, Sendable, Equatable {
    case simple
    case reducingBalance
    case flatRate
}

public struct LoanRateChange: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var effectiveDate: Date
    public var annualInterestRate: Double
    public var note: String?

    public init(
        id: UUID = UUID(),
        effectiveDate: Date = .now,
        annualInterestRate: Double,
        note: String? = nil
    ) {
        self.id = id
        self.effectiveDate = effectiveDate
        self.annualInterestRate = annualInterestRate
        self.note = note?.trimmed.isEmpty == true ? nil : note?.trimmed
    }

    public func validate() throws {
        guard effectiveDate.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid rate change date.")
        }
        guard annualInterestRate.isFinite, (0.0...100.0).contains(annualInterestRate) else {
            throw LedgerError.invalid("Enter an annual interest rate between 0% and 100%.")
        }
    }
}

public enum LoanInterestAccrual: String, Codable, CaseIterable, Identifiable, Sendable, Equatable {
    case off
    case dailyRest
    case monthlyRest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: "Off (manual sync)"
        case .dailyRest: "Daily rest (÷ 365)"
        case .monthlyRest: "Monthly rest (÷ 12)"
        }
    }

    public var shortLabel: String? {
        switch self {
        case .off: nil
        case .dailyRest: "Daily rest"
        case .monthlyRest: "Monthly rest"
        }
    }
}

public struct LoanConfig: Codable, Sendable, Equatable {
    public var interestMethod: LoanInterestMethod
    public var originalPrincipal: Int64
    public var tenureMonths: Int
    public var annualInterestRate: Double
    public var monthlyPaymentOverride: Int64?
    public var paidInstallments: Int
    public var startDate: Date?
    public var rateHistory: [LoanRateChange]
    public var lastSyncedAt: Date?
    public var interestAccrual: LoanInterestAccrual
    public var interestBillingDay: Int?

    private enum CodingKeys: String, CodingKey {
        case interestMethod, originalPrincipal, tenureMonths, annualInterestRate
        case monthlyPaymentOverride, paidInstallments, startDate, rateHistory, lastSyncedAt
        case interestAccrual, interestBillingDay
    }

    public init(
        interestMethod: LoanInterestMethod = .simple,
        originalPrincipal: Int64 = 0,
        tenureMonths: Int = 60,
        annualInterestRate: Double = 0,
        monthlyPaymentOverride: Int64? = nil,
        paidInstallments: Int = 0,
        startDate: Date? = nil,
        rateHistory: [LoanRateChange] = [],
        lastSyncedAt: Date? = nil,
        interestAccrual: LoanInterestAccrual = .off,
        interestBillingDay: Int? = nil
    ) {
        self.interestMethod = interestMethod
        self.originalPrincipal = originalPrincipal
        self.tenureMonths = tenureMonths
        self.annualInterestRate = annualInterestRate
        self.monthlyPaymentOverride = monthlyPaymentOverride
        self.paidInstallments = paidInstallments
        self.startDate = startDate
        self.rateHistory = rateHistory
        self.lastSyncedAt = lastSyncedAt
        self.interestAccrual = interestAccrual
        self.interestBillingDay = interestBillingDay
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        interestMethod = try container.decode(LoanInterestMethod.self, forKey: .interestMethod)
        originalPrincipal = try container.decode(Int64.self, forKey: .originalPrincipal)
        tenureMonths = try container.decode(Int.self, forKey: .tenureMonths)
        annualInterestRate = try container.decode(Double.self, forKey: .annualInterestRate)
        monthlyPaymentOverride = try container.decodeIfPresent(Int64.self, forKey: .monthlyPaymentOverride)
        paidInstallments = try container.decode(Int.self, forKey: .paidInstallments)
        startDate = try container.decodeIfPresent(Date.self, forKey: .startDate)
        rateHistory = try container.decode([LoanRateChange].self, forKey: .rateHistory)
        lastSyncedAt = try container.decodeIfPresent(Date.self, forKey: .lastSyncedAt)
        interestAccrual = try container.decodeIfPresent(LoanInterestAccrual.self, forKey: .interestAccrual) ?? .off
        interestBillingDay = try container.decodeIfPresent(Int.self, forKey: .interestBillingDay)
    }

    public var currentAnnualRate: Double {
        annualRate(asOf: .now)
    }

    public func annualRate(asOf date: Date) -> Double {
        let eligible = rateHistory.filter { $0.effectiveDate <= date }
        guard var best = eligible.first else { return annualInterestRate }
        for item in eligible.dropFirst() where item.effectiveDate >= best.effectiveDate {
            best = item
        }
        return best.annualInterestRate
    }

    public func validate() throws {
        guard (0...moneyLimit).contains(originalPrincipal) else {
            throw LedgerError.invalid("Enter a valid loan amount within the supported range.")
        }
        guard (1...600).contains(tenureMonths) else {
            throw LedgerError.invalid("Enter a loan period between 1 and 600 months.")
        }
        guard annualInterestRate.isFinite, (0.0...100.0).contains(annualInterestRate) else {
            throw LedgerError.invalid("Enter an annual interest rate between 0% and 100%.")
        }
        if let monthlyPaymentOverride {
            guard (1...moneyLimit).contains(monthlyPaymentOverride) else {
                throw LedgerError.invalid("Enter a positive monthly instalment within the supported range.")
            }
        }
        guard (0...tenureMonths).contains(paidInstallments) else {
            throw LedgerError.invalid("Paid instalments must be between 0 and the loan period.")
        }
        if let startDate, !startDate.timeIntervalSinceReferenceDate.isFinite {
            throw LedgerError.invalid("Enter a valid loan start date.")
        }
        if let lastSyncedAt, !lastSyncedAt.timeIntervalSinceReferenceDate.isFinite {
            throw LedgerError.invalid("Enter a valid sync date.")
        }
        if interestMethod != .simple, originalPrincipal <= 0 {
            throw LedgerError.invalid("Enter a positive loan amount for an amortizing or flat-rate loan.")
        }
        if let day = interestBillingDay {
            guard (1...31).contains(day) else {
                throw LedgerError.invalid("Choose a billing day between 1 and 31 for auto-interest.")
            }
        }
        if interestAccrual != .off {
            guard interestMethod == .reducingBalance else {
                throw LedgerError.invalid("Auto-interest accrual is only available for reducing balance loans.")
            }
            guard interestBillingDay != nil else {
                throw LedgerError.invalid("Choose a billing day between 1 and 31 for auto-interest.")
            }
            guard startDate != nil || lastSyncedAt != nil else {
                throw LedgerError.invalid("Set a loan start date for auto-interest accrual.")
            }
        }
        var rateIDs = Set<UUID>()
        for change in rateHistory {
            guard rateIDs.insert(change.id).inserted else {
                throw LedgerError.invalid("Duplicate rate change entry.")
            }
            try change.validate()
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
    public var includeInTotals: Bool
    public var countTransfersAsExpense: Bool
    public var transferExpenseCategory: String? {
        didSet { transferExpenseCategory = Self.normalized(transferExpenseCategory) }
    }
    public var creditCardConfig: CreditCardConfig?
    public var loanConfig: LoanConfig?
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
        case includeInTotals, countTransfersAsExpense, transferExpenseCategory
        case creditCardConfig, loanConfig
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
        includeInTotals: Bool = true,
        countTransfersAsExpense: Bool = false,
        transferExpenseCategory: String? = nil,
        creditCardConfig: CreditCardConfig? = nil,
        loanConfig: LoanConfig? = nil,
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
        self.includeInTotals = includeInTotals
        self.countTransfersAsExpense = kind.supportsTransferAsExpense ? countTransfersAsExpense : false
        self.transferExpenseCategory = kind.supportsTransferAsExpense ? Self.normalized(transferExpenseCategory) : nil
        self.creditCardConfig = kind == .creditCard ? creditCardConfig : nil
        self.loanConfig = kind == .loan ? loanConfig : nil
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
        includeInTotals = try container.decodeIfPresent(Bool.self, forKey: .includeInTotals) ?? true
        let decodedTransferExpense = try container.decodeIfPresent(Bool.self, forKey: .countTransfersAsExpense) ?? false
        countTransfersAsExpense = kind.supportsTransferAsExpense ? decodedTransferExpense : false
        transferExpenseCategory = kind.supportsTransferAsExpense
            ? Self.normalized(try container.decodeIfPresent(String.self, forKey: .transferExpenseCategory))
            : nil
        creditCardConfig = kind == .creditCard
            ? try container.decodeIfPresent(CreditCardConfig.self, forKey: .creditCardConfig)
            : nil
        loanConfig = kind == .loan
            ? try container.decodeIfPresent(LoanConfig.self, forKey: .loanConfig)
            : nil
        institution = Self.normalized(try container.decodeIfPresent(String.self, forKey: .institution))
        last4 = Self.normalized(try container.decodeIfPresent(String.self, forKey: .last4))
        openedAt = try container.decodeIfPresent(Date.self, forKey: .openedAt)
        revision = try container.decodeIfPresent(UUID.self, forKey: .revision)
    }

    public var effectiveTransferExpenseCategory: String {
        transferExpenseCategory ?? kind.defaultTransferExpenseCategory
    }

    private static func normalized(_ value: String?) -> String? {
        guard let trimmed = value?.trimmed, !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
