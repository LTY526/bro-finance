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
        case goalMovement(UUID)
        case adjustment(UUID)
    }

    let id: ID
    let purchaseID: UUID?
    let goalMovement: GoalMovement?
    let isAdjustment: Bool
    let title: String
    let category: String
    let date: Date
    let amount: Int64
    let currencyCode: String
    let description: String
    private let accountNames: [String]

    init(
        id: ID,
        purchaseID: UUID?,
        goalMovement: GoalMovement? = nil,
        isAdjustment: Bool = false,
        title: String,
        category: String,
        date: Date,
        amount: Int64,
        currencyCode: String,
        description: String,
        accountNames: [String]
    ) {
        self.id = id
        self.purchaseID = purchaseID
        self.goalMovement = goalMovement
        self.isAdjustment = isAdjustment
        self.title = title
        self.category = category
        self.date = date
        self.amount = amount
        self.currencyCode = currencyCode
        self.description = description
        self.accountNames = accountNames
    }

    var subtitle: String {
        "\(description) · \(date.formatted(date: .abbreviated, time: .omitted))"
    }

    func subtitle(showDate: Bool) -> String {
        showDate ? subtitle : description
    }

    private var searchKind: String {
        switch id {
        case .charge: "expense charge"
        case .income: "income"
        case .transferOut, .transferIn: "transfer"
        case .repayment: "repayment"
        case .goalMovement: "savings goal pot reserve release top up withdraw"
        case .adjustment: "adjustment balance sync loan"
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

        for movement in ledger.goalMovements(for: accountID) {
            let noteSuffix = movement.note.isEmpty ? "" : " · \(movement.note)"
            let desc = (movement.kind == .goalReserve ? "Pot top up" : "Pot withdrawal") + noteSuffix
            entries.append(Self(
                id: .goalMovement(movement.id),
                purchaseID: movement.id,
                goalMovement: movement,
                title: movement.routeTitle,
                category: "Savings Goal",
                date: movement.date,
                amount: movement.kind == .goalReserve ? -movement.amount : movement.amount,
                currencyCode: movement.currencyCode,
                description: desc,
                accountNames: [movement.accountName, movement.goalName]
            ))
        }

        for adjustment in ledger.balanceAdjustments where adjustment.accountID == accountID {
            entries.append(Self(
                id: .adjustment(adjustment.id),
                purchaseID: nil,
                isAdjustment: true,
                title: "Loan balance sync",
                category: "Adjustment",
                date: adjustment.date,
                amount: adjustment.deltaCents,
                currencyCode: accountCurrency,
                description: adjustment.note ?? "Synced balance to bank statement",
                accountNames: [accountName(accountID)]
            ))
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
    let reserved: Int64
    let available: Int64
    let currencyCode: String
    let baseBalance: Int64
    let baseReserved: Int64
    let baseAvailable: Int64
    let owed: Int64
    let baseOwed: Int64
    let isForeign: Bool
    var id: UUID { account.id }

    init(_ account: Account, in ledger: Ledger) {
        self.account = account
        balance = ledger.balance(for: account.id)
        reserved = ledger.reservedAmount(for: account.id)
        available = Int64(clamping: Int128(balance) - Int128(reserved))
        currencyCode = ledger.currency(for: account)
        isForeign = currencyCode != ledger.currencyCode
        baseBalance = ledger.convert(balance, from: currencyCode, to: ledger.currencyCode)
        baseReserved = ledger.convert(reserved, from: currencyCode, to: ledger.currencyCode)
        baseAvailable = Int64(clamping: Int128(baseBalance) - Int128(baseReserved))
        owed = account.kind.isLiability && balance < 0 ? Int64(clamping: balance.magnitude) : 0
        baseOwed = ledger.convert(owed, from: currencyCode, to: ledger.currencyCode)
    }

    var label: String {
        guard account.kind.isLiability else { return "Balance" }
        guard balance > 0 else { return "Amount owed" }
        return account.kind == .creditCard ? "Card credit" : "Credit"
    }

    var displayAmount: Int64 { owed > 0 ? owed : balance }
}

struct AccountGroupSection: Identifiable {
    let kind: AccountKind
    let items: [AccountBalance]
    let subtotalBaseCents: Int64
    var id: AccountKind { kind }
}

struct AccountSummary {
    let balances: [AccountBalance]
    let archivedBalances: [AccountBalance]
    let groupedSections: [AccountGroupSection]
    let net: Int64?
    let available: Int64?
    let reserved: Int64?
    let debt: Int64?
    let totalHeldInstallments: Int64

    var standardBalances: [AccountBalance] {
        balances.filter { $0.account.kind != .investment }
    }

    var investmentBalances: [AccountBalance] {
        balances.filter { $0.account.kind == .investment }
    }

    init(_ ledger: Ledger) {
        let visible = ledger.visibleAccounts.map { AccountBalance($0, in: ledger) }
        let activeBalances = visible.filter { !$0.account.isArchived }
        balances = activeBalances
        archivedBalances = visible.filter { $0.account.isArchived }
        groupedSections = ledger.accountGroupOrder.compactMap { kind in
            let items = activeBalances.filter { $0.account.kind == kind }
            guard !items.isEmpty else { return nil }
            let subtotal = Int64(clamping: items.reduce(Int128(0)) { partial, item in
                partial + (item.account.includeInTotals ? Int128(item.baseBalance) : 0)
            })
            return AccountGroupSection(kind: kind, items: items, subtotalBaseCents: subtotal)
        }
        let included = visible.filter(\.account.includeInTotals)
        net = Int64(exactly: included.reduce(Int128(0)) { $0 + Int128($1.baseBalance) })
        available = Int64(exactly: included.reduce(Int128(0)) {
            $0 + ($1.account.kind.isLiquid ? Int128($1.baseAvailable) : 0)
        })
        reserved = Int64(exactly: included.reduce(Int128(0)) {
            $0 + ($1.account.kind.isLiquid ? Int128($1.baseReserved) : 0)
        })
        debt = Int64(exactly: included.reduce(Int128(0)) { $0 + Int128($1.baseOwed) })
        totalHeldInstallments = ledger.totalHeldInstallmentsInBaseCurrency()
    }
}
