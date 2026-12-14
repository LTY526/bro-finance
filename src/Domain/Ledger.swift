import Foundation

let moneyLimit: Int64 = 1_000_000_000_000

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public struct Ledger: Codable, Sendable, Equatable {
    private static let chargeLimitAllowingForOpeningBalance = Int128(Int64.max - moneyLimit)
    public static let supportedCurrencies = ["MYR", "USD", "SGD", "AUD", "CAD", "EUR", "GBP", "HKD", "THB", "INR", "CNY", "NZD", "PHP"]
    public private(set) var currencyCode: String
    public private(set) var accounts: [Account]
    public private(set) var purchases: [Purchase]
    private var retiredIDs: Set<UUID> = []

    public init(accounts: [Account] = [], purchases: [Purchase] = [], currencyCode: String = "USD") {
        self.currencyCode = currencyCode
        self.accounts = accounts
        self.purchases = purchases
    }

    public var canChangeCurrency: Bool {
        purchases.isEmpty && accounts.allSatisfy { $0.openingBalance == 0 }
    }

    package mutating func changeCurrency(_ code: String) throws {
        guard canChangeCurrency else {
            throw LedgerError.currencyLocked
        }
        currencyCode = code
    }

    package func validate() throws {
        guard Self.supportedCurrencies.contains(currencyCode) else { throw LedgerError.invalid("Choose a supported currency.") }
        var names = Set<String>()
        var ids = retiredIDs
        for account in accounts {
            guard names.insert(account.name.trimmed.lowercased()).inserted else {
                throw LedgerError.invalid("Choose a different name for this account.")
            }
            guard ids.insert(account.id).inserted, !account.name.trimmed.isEmpty,
                  (-moneyLimit...moneyLimit).contains(account.openingBalance) else {
                throw LedgerError.invalid("Check the account name, unique ID and opening balance.")
            }
        }
        let accountIDs = Set(accounts.map(\.id))
        var charges: Int128 = 0
        for purchase in purchases {
            try purchase.validate(accounts: accountIDs, ids: &ids)
            charges += Int128(purchase.total)
        }
        guard charges <= Self.chargeLimitAllowingForOpeningBalance else {
            throw LedgerError.invalid("The ledger is too large to calculate balances safely.")
        }
    }

    package mutating func save(_ account: Account) throws {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else {
            accounts.append(account)
            return
        }
        guard accounts[index] != account else { return }
        guard accounts[index].revision == account.revision else { throw LedgerError.staleEdit }
        accounts[index] = account
        accounts[index].revision = UUID()
    }

    package mutating func save(_ purchase: Purchase) throws {
        guard let index = purchases.firstIndex(where: { $0.id == purchase.id }) else {
            guard purchase.repayments.isEmpty else { throw LedgerError.staleEdit }
            purchases.append(purchase)
            return
        }
        let old = purchases[index]
        guard old != purchase else { return }
        guard old.revision == purchase.revision, old.repayments == purchase.repayments else {
            throw LedgerError.staleEdit
        }
        if !old.repayments.isEmpty {
            let lockedFieldChanged = old.kind != purchase.kind ||
                old.destinationAccountID != purchase.destinationAccountID ||
                old.total != purchase.total ||
                old.accountID != purchase.accountID ||
                old.date != purchase.date
            let updatedShareIDs = Set(purchase.shares.map(\.id))
            let removedRepaidFriend = old.repayments.contains { !updatedShareIDs.contains($0.shareID) }
            if lockedFieldChanged || removedRepaidFriend {
                throw old.paymentBlock
            }
        }
        purchases[index] = purchase
        purchases[index].revision = UUID()
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = purchases.firstIndex(where: { $0.id == id }) else { throw LedgerError.unknownPurchase }
        return index
    }

    package mutating func deletePurchase(id: UUID) throws {
        let index = try index(of: id)
        guard purchases[index].repayments.isEmpty else { throw purchases[index].paymentBlock }
        purchases.remove(at: index)
        retiredIDs.insert(id)
    }

    package mutating func record(_ payment: Repayment, for id: UUID, settleShare: Bool = false) throws {
        let index = try index(of: id)
        if let existing = purchases[index].repayments.first(where: { $0.id == payment.id }) {
            guard existing == payment else { throw LedgerError.duplicatePayment }
            if settleShare, let shareIndex = purchases[index].shares.firstIndex(where: { $0.id == payment.shareID }),
               !purchases[index].shares[shareIndex].isSettled {
                purchases[index].shares[shareIndex].isSettled = true
                purchases[index].revision = UUID()
            }
            return
        }
        guard !retiredIDs.contains(payment.id) else { throw LedgerError.duplicatePayment }
        purchases[index].repayments.append(payment)
        if settleShare, let shareIndex = purchases[index].shares.firstIndex(where: { $0.id == payment.shareID }) {
            purchases[index].shares[shareIndex].isSettled = true
        }
        purchases[index].revision = UUID()
    }

    package mutating func setSettled(_ settled: Bool, for shareID: UUID, in purchaseID: UUID) throws {
        let index = try index(of: purchaseID)
        guard let shareIndex = purchases[index].shares.firstIndex(where: { $0.id == shareID }) else {
            throw LedgerError.invalid("This friend share no longer exists on the purchase.")
        }
        purchases[index].shares[shareIndex].isSettled = settled
        purchases[index].revision = UUID()
    }

    package mutating func undo(repaymentID: UUID, for id: UUID) throws {
        let index = try index(of: id)
        guard let row = purchases[index].repayments.firstIndex(where: { $0.id == repaymentID }) else {
            throw LedgerError.unknownPayment
        }
        let shareID = purchases[index].repayments[row].shareID
        purchases[index].repayments.remove(at: row)
        if let shareIndex = purchases[index].shares.firstIndex(where: { $0.id == shareID }) {
            purchases[index].shares[shareIndex].isSettled = false
        }
        retiredIDs.insert(repaymentID)
        purchases[index].revision = UUID()
    }
}

private extension Purchase {
    var paymentBlock: LedgerError {
        let repaidShareIDs = Set(repayments.map(\.shareID))
        return .linkedPayments(friends: shares.filter { repaidShareIDs.contains($0.id) }.map(\.name))
    }
}
