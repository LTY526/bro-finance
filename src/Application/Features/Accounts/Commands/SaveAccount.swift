import Domain

public extension LedgerSession {
    func saveAccount(_ account: Account) throws {
        try commit { try $0.save(account) }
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
