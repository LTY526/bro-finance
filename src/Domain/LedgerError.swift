import Foundation

public enum LedgerError: LocalizedError, Equatable {
    case invalid(String)
    case staleEdit
    case linkedPayments(friends: [String])
    case overpayment
    case unknownPayment
    case unknownPurchase
    case duplicatePayment
    case currencyLocked

    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): reason
        case .staleEdit: "This record changed. Reopen it before editing."
        case .linkedPayments(let friends):
            "Undo repayments from \(friends.formatted()) before changing or deleting this bill."
        case .overpayment: "The amount exceeds this friend’s remaining share."
        case .unknownPayment: "This payment no longer exists on the purchase."
        case .unknownPurchase: "This purchase no longer exists."
        case .duplicatePayment: "This payment was already recorded or undone."
        case .currencyLocked: "Choose a currency before recording expenses or opening balances."
        }
    }
}
