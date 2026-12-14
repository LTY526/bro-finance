import Application
import Domain
import Foundation

struct AccountActivity: Identifiable {
    enum ID: Hashable {
        case charge(UUID)
        case income(UUID)
        case transferOut(UUID)
        case transferIn(UUID)
        case repayment(UUID)
    }

    let id: ID
    let purchaseID: UUID
    let title: String
    let category: String
    let date: Date
    let amount: Int64
    let currencyCode: String
    let description: String
    private let accountNames: [String]

    var subtitle: String {
        "\(description) · \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    private var searchKind: String {
        switch id {
        case .charge: "expense charge"
        case .income: "income"
        case .transferOut, .transferIn: "transfer"
        case .repayment: "repayment"
        }
    }

    static func history(for accountID: UUID, in ledger: Ledger, search: String = "") -> [Self] {
        let names = Dictionary(
            ledger.accounts.map { ($0.id, $0.name) },
            uniquingKeysWith: { first, _ in first }
        )
        let accountCurrency = ledger.currency(for: accountID)
        func accountName(_ id: UUID?) -> String {
            id.flatMap { names[$0] } ?? "Unknown account"
        }

        var entries: [Self] = []
        for purchase in ledger.purchases {
            switch purchase.kind {
            case .expense:
                if purchase.accountID == accountID {
                    let friends = purchase.shares.map(\.name).joined(separator: ", ")
                    entries.append(Self(
                        id: .charge(purchase.id), purchaseID: purchase.id,
                        title: purchase.title, category: purchase.category,
                        date: purchase.date, amount: -purchase.total,
                        currencyCode: accountCurrency,
                        description: friends.isEmpty ? "Paid" : "Paid · Split with \(friends)",
                        accountNames: [accountName(purchase.accountID)]
                    ))
                }
                for receipt in purchase.repayments where receipt.accountID == accountID {
                    guard let friend = purchase.shares.first(where: { $0.id == receipt.shareID }) else { continue }
                    entries.append(Self(
                        id: .repayment(receipt.id), purchaseID: purchase.id,
                        title: purchase.title, category: purchase.category,
                        date: receipt.date, amount: receipt.creditedAmount ?? receipt.amount,
                        currencyCode: accountCurrency,
                        description: "Received from \(friend.name)",
                        accountNames: [accountName(receipt.accountID)]
                    ))
                }
            case .income:
                if purchase.accountID == accountID {
                    entries.append(Self(
                        id: .income(purchase.id), purchaseID: purchase.id,
                        title: purchase.title, category: purchase.category,
                        date: purchase.date, amount: purchase.total,
                        currencyCode: accountCurrency,
                        description: "Received",
                        accountNames: [accountName(purchase.accountID)]
                    ))
                }
            case .transfer:
                let sourceName = accountName(purchase.accountID)
                let destName = accountName(purchase.destinationAccountID)
                if purchase.accountID == accountID {
                    entries.append(Self(
                        id: .transferOut(purchase.id), purchaseID: purchase.id,
                        title: purchase.title, category: purchase.category,
                        date: purchase.date, amount: -purchase.total,
                        currencyCode: accountCurrency,
                        description: "Transfer to \(destName)",
                        accountNames: [sourceName, destName]
                    ))
                }
                if purchase.destinationAccountID == accountID {
                    entries.append(Self(
                        id: .transferIn(purchase.id), purchaseID: purchase.id,
                        title: purchase.title, category: purchase.category,
                        date: purchase.date, amount: purchase.destinationTotal ?? purchase.total,
                        currencyCode: accountCurrency,
                        description: "Transfer from \(sourceName)",
                        accountNames: [sourceName, destName]
                    ))
                }
            }
        }

        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            entries = entries.filter { entry in
                let amount = MoneyInput.display(entry.amount, currency: entry.currencyCode)
                let categoryTerms = entry.category.replacingOccurrences(of: "/", with: " ")
                let accounts = entry.accountNames.joined(separator: " ")
                let metadata = "\(entry.title) \(entry.category) \(categoryTerms) \(entry.subtitle) \(accounts) \(amount) \(entry.searchKind)"
                return metadata.localizedStandardContains(query)
            }
        }
        return entries.sorted { $0.date > $1.date }
    }
}

struct AccountBalance: Identifiable {
    let account: Account
    let balance: Int64
    let currencyCode: String
    let baseBalance: Int64
    let baseOwed: Int64
    let isForeign: Bool
    var id: UUID { account.id }

    init(_ account: Account, in ledger: Ledger) {
        self.account = account
        balance = ledger.balance(for: account.id)
        currencyCode = ledger.currency(for: account)
        isForeign = currencyCode != ledger.currencyCode
        baseBalance = ledger.convert(balance, from: currencyCode, to: ledger.currencyCode)
        let nativeOwed: Int64 = account.kind == .creditCard && balance < 0 ? -balance : 0
        baseOwed = ledger.convert(nativeOwed, from: currencyCode, to: ledger.currencyCode)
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
        balances = ledger.activeAccounts.map { AccountBalance($0, in: ledger) }
        net = Int64(exactly: balances.reduce(Int128(0)) { $0 + Int128($1.baseBalance) })
        debt = Int64(exactly: balances.reduce(Int128(0)) { $0 + Int128($1.baseOwed) })
    }
}
