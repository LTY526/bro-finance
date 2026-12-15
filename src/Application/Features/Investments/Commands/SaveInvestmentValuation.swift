import Domain
import Foundation

public extension LedgerSession {
    func saveInvestmentValuation(_ valuation: InvestmentValuation) throws {
        try commit { try $0.saveInvestmentValuation(valuation) }
    }

    func deleteInvestmentValuation(id: UUID) throws {
        try commit { try $0.deleteInvestmentValuation(id: id) }
    }
}
