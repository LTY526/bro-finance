import Domain
import Foundation

public extension LedgerSession {
    func savePurchase(_ purchase: Purchase) throws {
        try commit { try $0.save(purchase) }
    }

    func deletePurchase(id: UUID) throws {
        try commit { try $0.deletePurchase(id: id) }
    }
}
