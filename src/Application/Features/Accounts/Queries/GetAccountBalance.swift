import Domain
import Foundation

public extension Ledger {
    func balance(for accountID: UUID) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        var total = Int128(cashFlowBalance(for: accountID))
        if account.kind == .investment {
            for item in resolvedInvestmentValuations(for: accountID) {
                total += Int128(item.gainCents)
            }
        }
        return Int64(clamping: total)
    }
}
