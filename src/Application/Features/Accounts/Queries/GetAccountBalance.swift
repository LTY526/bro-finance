import Domain
import Foundation

public extension Ledger {
    func balance(for accountID: UUID) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        var balance = Int128(account.openingBalance)
        for purchase in purchases {
            if purchase.accountID == accountID { balance -= Int128(purchase.total) }
            for payment in purchase.repayments where payment.accountID == accountID {
                balance += Int128(payment.amount)
            }
        }
        return Int64(clamping: balance)
    }
}
