import Domain
import Foundation

public extension LedgerSession {
    func saveBudget(_ budget: Budget) throws {
        try commit { try $0.saveBudget(budget) }
    }

    func deleteBudget(id: UUID) throws {
        try commit { try $0.deleteBudget(id: id) }
    }
}
