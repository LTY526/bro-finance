import Application
import Domain
import Foundation

struct AccountActivity: Identifiable {
    enum ID: Hashable {
        case charge(UUID)
        case repayment(UUID)
    }

    let id: ID
    let purchaseID: UUID
    let title: String
    let category: String
    let date: Date
    let amount: Int64
    let description: String

    var subtitle: String {
        "\(description) · \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    static func history(for accountID: UUID, in ledger: Ledger, search: String = "") -> [Self] {
        var entries: [Self] = []
        for purchase in ledger.purchases {
            if purchase.accountID == accountID {
                let friends = purchase.shares.map(\.name).joined(separator: ", ")
                entries.append(Self(
                    id: .charge(purchase.id), purchaseID: purchase.id,
                    title: purchase.title, category: purchase.category,
                    date: purchase.date, amount: -purchase.total,
                    description: friends.isEmpty ? "Paid" : "Paid · Split with \(friends)"
                ))
            }
            for receipt in purchase.repayments where receipt.accountID == accountID {
                guard let friend = purchase.shares.first(where: { $0.id == receipt.shareID }) else { continue }
                entries.append(Self(
                    id: .repayment(receipt.id), purchaseID: purchase.id,
                    title: purchase.title, category: purchase.category,
                    date: receipt.date, amount: receipt.amount,
                    description: "Received from \(friend.name)"
                ))
            }
        }

        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            entries = entries.filter { entry in
                let amount = MoneyInput.display(entry.amount, currency: ledger.currencyCode)
                let kind = entry.amount > 0 ? "repayment" : "charge"
                let metadata = "\(entry.title) \(entry.category) \(entry.subtitle) \(amount) \(kind)"
                return metadata.localizedStandardContains(query)
            }
        }
        return entries.sorted { $0.date > $1.date }
    }
}

struct AccountBalance: Identifiable {
    let account: Account
    let balance: Int64
    var id: UUID { account.id }

    init(_ account: Account, in ledger: Ledger) {
        self.account = account
        balance = ledger.balance(for: account.id)
    }

    var owed: Int64 {
        account.kind == .creditCard && balance < 0 ? -balance : 0
    }

    var label: String {
        guard account.kind == .creditCard else { return "Balance" }
        return balance > 0 ? "Card credit" : "Amount owed"
    }

    var displayAmount: Int64 { owed > 0 ? owed : balance }
}

struct AccountSummary {
    let balances: [AccountBalance]
    let net: Int64?
    let debt: Int64?

    init(_ ledger: Ledger) {
        balances = ledger.accounts.map { AccountBalance($0, in: ledger) }
        net = Int64(exactly: balances.reduce(Int128(0)) { $0 + Int128($1.balance) })
        debt = Int64(exactly: balances.reduce(Int128(0)) { $0 + Int128($1.owed) })
    }
}
