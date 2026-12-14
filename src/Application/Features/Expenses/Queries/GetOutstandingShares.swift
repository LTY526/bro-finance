import Domain
import Foundation

public struct OutstandingShare: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let purchaseID: UUID
    public let title: String
    public let date: Date
    public let name: String
    public let remaining: Int64
    public let currencyCode: String
}

public extension Ledger {
    var outstanding: Int64 {
        Int64(clamping: purchases.reduce(Int128(0)) { total, purchase in
            total + Int128(convert(purchase.outstanding, from: currency(for: purchase.accountID), to: currencyCode))
        })
    }

    var outstandingShares: [OutstandingShare] {
        purchases.reversed().flatMap { purchase in
            purchase.shares.compactMap { share -> OutstandingShare? in
                let remaining = purchase.remaining(for: share.id)
                guard remaining > 0 else { return nil }
                return OutstandingShare(id: share.id, purchaseID: purchase.id, title: purchase.title,
                                        date: purchase.date, name: share.name, remaining: remaining,
                                        currencyCode: currency(for: purchase.accountID))
            }
        }
    }
}
