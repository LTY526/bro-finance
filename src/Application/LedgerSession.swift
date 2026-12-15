import Domain
import Observation

@Observable
public final class LedgerSession {
    private let store: any PurchaseStore
    public private(set) var ledger: Ledger

    public init(store: any PurchaseStore, initial: Ledger = Ledger()) throws {
        self.store = store
        let stored = try store.load()
        if stored == Ledger(), initial != stored {
            try initial.validate()
            try store.save(initial)
            ledger = initial
        } else {
            try stored.validate()
            ledger = stored
        }
    }

    public func setMonthStartDay(_ day: Int) throws {
        try commit { try $0.setMonthStartDay(day) }
    }

    func commit<Result>(_ change: (inout Ledger) throws -> Result) throws -> Result {
        var next = ledger
        let result = try change(&next)
        guard next != ledger else { return result }
        try replaceLedger(next)
        return result
    }

    public func clearTransactions() throws {
        try commit { $0.clearTransactions() }
    }

    public func replaceLedger(_ next: Ledger) throws {
        try next.validate()
        try store.save(next)
        ledger = next
    }

    public func reload() throws {
        let stored = try store.load()
        try stored.validate()
        ledger = stored
    }
}
