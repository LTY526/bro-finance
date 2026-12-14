import Domain
import Foundation

public extension LedgerSession {
    func saveAccount(_ account: Account) throws {
        try commit { try $0.save(account) }
    }

    func deleteAccount(id: UUID) throws {
        try commit { try $0.deleteAccount(id: id) }
    }

    func changeCurrency(_ code: String) throws {
        try commit { try $0.changeCurrency(code) }
    }

    func setExchangeRate(_ rate: Double, for currency: String) throws {
        try commit { try $0.setExchangeRate(rate, for: currency) }
    }

    func resetExchangeRate(for currency: String) throws {
        try commit { $0.resetExchangeRate(for: currency) }
    }
}
