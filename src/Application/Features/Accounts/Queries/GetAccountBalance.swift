import Domain
import Foundation

public extension Ledger {
    func balance(for accountID: UUID) -> Int64 {
        cashFlowBalance(for: accountID)
    }
}
