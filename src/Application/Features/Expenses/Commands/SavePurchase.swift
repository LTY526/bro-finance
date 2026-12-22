import Domain
import Foundation

public extension LedgerSession {
    func savePurchase(_ purchase: Purchase, now: Date = .now) throws {
        try commit { try $0.save(purchase, now: now) }
    }

    func deletePurchase(id: UUID) throws {
        try commit { try $0.deletePurchase(id: id) }
    }
}
