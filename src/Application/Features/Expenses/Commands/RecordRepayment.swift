import Domain
import Foundation

public extension LedgerSession {
    func record(_ repayment: Repayment, for purchaseID: UUID, settleShare: Bool = false, now: Date = .now) throws {
        try commit { try $0.record(repayment, for: purchaseID, settleShare: settleShare, now: now) }
    }

    func setSettled(_ settled: Bool, shareID: UUID, for purchaseID: UUID, now: Date = .now) throws {
        try commit { try $0.setSettled(settled, for: shareID, in: purchaseID, now: now) }
    }

    func undo(repaymentID: UUID, for purchaseID: UUID, now: Date = .now) throws {
        try commit { try $0.undo(repaymentID: repaymentID, for: purchaseID, now: now) }
    }
}
