import Domain

public protocol PurchaseStore {
    func load() throws -> Ledger
    func save(_ ledger: Ledger) throws
}
