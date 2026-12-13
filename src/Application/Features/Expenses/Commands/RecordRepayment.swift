import Domain
import Foundation

public extension LedgerSession {
    func record(_ repayment: Repayment, for purchaseID: UUID) throws {
        try commit { try $0.record(repayment, for: purchaseID) }
    }

    func undo(repaymentID: UUID, for purchaseID: UUID) throws {
        try commit { try $0.undo(repaymentID: repaymentID, for: purchaseID) }
    }
}
