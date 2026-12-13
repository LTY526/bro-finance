import Domain

public extension LedgerSession {
    func saveAccount(_ account: Account) throws {
        try commit { try $0.save(account) }
    }

    func changeCurrency(_ code: String) throws {
        try commit { try $0.changeCurrency(code) }
    }
}
