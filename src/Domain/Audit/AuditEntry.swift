import Foundation

public enum AuditAction: String, Codable, Sendable, CaseIterable {
    case purchaseCreated
    case purchaseUpdated
    case purchaseDeleted
    case repaymentRecorded
    case repaymentUndone
    case shareSettled
    case accountCreated
    case accountUpdated
    case accountDeleted
    case loanBalanceSynced
    case loanRateUpdated
    case exchangeRateUpdated
    case exchangeRatesSynced
    case currencyChanged
    case historicalFXModeChanged
    case budgetSaved
    case budgetDeleted
    case categoryUpdated
    case scheduleSaved
    case scheduleDeleted
    case schedulePosted
    case goalSaved
    case goalDeleted
    case goalMoved
    case valuationSaved
    case valuationDeleted
    case settingsUpdated
    case backupRestored
    case transactionsCleared
    case ledgerReset

    public var displayName: String {
        switch self {
        case .purchaseCreated: "Transaction created"
        case .purchaseUpdated: "Transaction updated"
        case .purchaseDeleted: "Transaction deleted"
        case .repaymentRecorded: "Repayment recorded"
        case .repaymentUndone: "Repayment undone"
        case .shareSettled: "Split settled"
        case .accountCreated: "Account created"
        case .accountUpdated: "Account updated"
        case .accountDeleted: "Account deleted"
        case .loanBalanceSynced: "Loan balance synced"
        case .loanRateUpdated: "Loan rate updated"
        case .exchangeRateUpdated: "Exchange rate updated"
        case .exchangeRatesSynced: "Exchange rates synced"
        case .currencyChanged: "Main currency changed"
        case .historicalFXModeChanged: "FX report mode changed"
        case .budgetSaved: "Budget saved"
        case .budgetDeleted: "Budget deleted"
        case .categoryUpdated: "Category updated"
        case .scheduleSaved: "Schedule saved"
        case .scheduleDeleted: "Schedule deleted"
        case .schedulePosted: "Schedule posted"
        case .goalSaved: "Savings goal saved"
        case .goalDeleted: "Savings goal deleted"
        case .goalMoved: "Savings goal updated"
        case .valuationSaved: "Valuation saved"
        case .valuationDeleted: "Valuation deleted"
        case .settingsUpdated: "Settings updated"
        case .backupRestored: "Backup restored"
        case .transactionsCleared: "Transactions cleared"
        case .ledgerReset: "Ledger reset"
        }
    }
}

public struct AuditEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let timestamp: Date
    public let action: AuditAction
    public let entityKind: String
    public let entityID: UUID?
    public let summary: String
    /// Amount-free summary used when `PrivacyLock.hideBalances` is active.
    public let redactedSummary: String?
    public let changedFields: [String]

    public init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        action: AuditAction,
        entityKind: String,
        entityID: UUID? = nil,
        summary: String,
        redactedSummary: String? = nil,
        changedFields: [String] = []
    ) {
        self.id = id
        self.timestamp = timestamp
        self.action = action
        self.entityKind = entityKind
        self.entityID = entityID
        self.summary = summary
        self.redactedSummary = redactedSummary
        self.changedFields = changedFields
    }

    public func displayedSummary(hideBalances: Bool) -> String {
        if hideBalances, let redactedSummary, !redactedSummary.isEmpty {
            return redactedSummary
        }
        return summary
    }

    public static func formatCents(_ cents: Int64, currency: String) -> String {
        let sign = cents < 0 ? "-" : ""
        let mag = cents.magnitude
        return "\(sign)\(mag / 100).\(String(format: "%02d", Int(mag % 100))) \(currency)"
    }
}
