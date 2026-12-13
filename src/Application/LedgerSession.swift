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

    func commit(_ change: (inout Ledger) throws -> Void) throws {
        var next = ledger
        try change(&next)
        guard next != ledger else { return }
        try next.validate()
        try store.save(next)
        ledger = next
    }
}
