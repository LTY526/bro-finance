import Foundation

let moneyLimit: Int64 = 1_000_000_000_000

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public struct Ledger: Codable, Sendable, Equatable {
    private static let chargeLimitAllowingForOpeningBalance = Int128(Int64.max - moneyLimit)
    public static let supportedCurrencies = [
        "MYR", "USD", "SGD", "AUD", "CAD", "EUR", "GBP", "HKD", "THB", "INR", "CNY", "NZD", "PHP", "JPY", "IDR"
    ]
    private static let defaultUnitsPerUSD: [String: Double] = [
        "USD": 1.0,
        "MYR": 4.45,
        "SGD": 1.34,
        "AUD": 1.54,
        "CAD": 1.40,
        "EUR": 0.92,
        "GBP": 0.79,
        "HKD": 7.78,
        "THB": 34.5,
        "INR": 84.5,
        "CNY": 7.25,
        "NZD": 1.68,
        "PHP": 58.0,
        "JPY": 154.0,
        "IDR": 15_900.0
    ]

    public private(set) var currencyCode: String
    public private(set) var accounts: [Account]
    public private(set) var purchases: [Purchase]
    public private(set) var schedules: [RecurringSchedule]
    public private(set) var exchangeRates: [String: Double]
    public private(set) var categories: [CategoryGroupDefinition]
    public private(set) var monthStartDay: Int
    public private(set) var budgets: [Budget]
    public private(set) var investmentValuations: [InvestmentValuation]
    private var retiredIDs: Set<UUID> = []

    private enum CodingKeys: String, CodingKey {
        case currencyCode, accounts, purchases, schedules, exchangeRates, categories, monthStartDay, budgets, investmentValuations, retiredIDs
    }

    public init(
        accounts: [Account] = [],
        purchases: [Purchase] = [],
        schedules: [RecurringSchedule] = [],
        currencyCode: String = "USD",
        exchangeRates: [String: Double] = [:],
        categories: [CategoryGroupDefinition] = CategoryGroupDefinition.defaultGroups,
        monthStartDay: Int = 1,
        budgets: [Budget] = [],
        investmentValuations: [InvestmentValuation] = []
    ) {
        self.currencyCode = currencyCode
        self.accounts = accounts
        self.purchases = purchases
        self.schedules = schedules
        self.exchangeRates = exchangeRates
        self.categories = categories
        self.monthStartDay = monthStartDay
        self.budgets = budgets
        self.investmentValuations = investmentValuations
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currencyCode = try container.decode(String.self, forKey: .currencyCode)
        accounts = try container.decode([Account].self, forKey: .accounts)
        purchases = try container.decode([Purchase].self, forKey: .purchases)
        schedules = try container.decode([RecurringSchedule].self, forKey: .schedules)
        exchangeRates = try container.decode([String: Double].self, forKey: .exchangeRates)
        categories = try container.decode([CategoryGroupDefinition].self, forKey: .categories)
        monthStartDay = try container.decode(Int.self, forKey: .monthStartDay)
        budgets = try container.decode([Budget].self, forKey: .budgets)
        investmentValuations = try container.decodeIfPresent([InvestmentValuation].self, forKey: .investmentValuations) ?? []
        retiredIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .retiredIDs) ?? []
    }

    public var canChangeCurrency: Bool { true }
    public var activeAccounts: [Account] { accounts.filter { !$0.isDeleted && !$0.isArchived } }
    public var visibleAccounts: [Account] { accounts.filter { !$0.isDeleted } }
    public var archivedAccounts: [Account] { accounts.filter { !$0.isDeleted && $0.isArchived } }

    public func canArchiveAccount(id: UUID) -> Bool {
        let active = activeAccounts
        return active.count > 1 && active.contains { $0.id == id }
    }

    public func canDeleteAccount(id: UUID) -> Bool {
        guard let account = accounts.first(where: { $0.id == id && !$0.isDeleted }) else { return false }
        return account.isArchived || activeAccounts.count > 1
    }

    public static func defaultRate(from source: String, to target: String) -> Double {
        guard source != target else { return 1.0 }
        guard let sourcePerUSD = defaultUnitsPerUSD[source],
              let targetPerUSD = defaultUnitsPerUSD[target],
              sourcePerUSD > 0, targetPerUSD > 0 else {
            return 1.0
        }
        return targetPerUSD / sourcePerUSD
    }

    public func currency(for account: Account) -> String {
        account.currencyCode
    }

    public func currency(for accountID: UUID) -> String {
        accounts.first(where: { $0.id == accountID })?.currencyCode ?? currencyCode
    }

    public func hasInvestmentValuations(for accountID: UUID) -> Bool {
        investmentValuations.contains { $0.accountID == accountID }
    }

    public func hasActivity(for accountID: UUID) -> Bool {
        if hasInvestmentValuations(for: accountID) { return true }
        if schedules.contains(where: { $0.accountID == accountID || $0.destinationAccountID == accountID }) { return true }
        return purchases.contains { purchase in
            purchase.accountID == accountID
                || purchase.destinationAccountID == accountID
                || purchase.repayments.contains { $0.accountID == accountID }
        }
    }

    public func cashFlowBalance(for accountID: UUID) -> Int64 {
        guard let account = accounts.first(where: { $0.id == accountID }) else { return 0 }
        var balance = Int128(account.openingBalance)
        for purchase in purchases {
            switch purchase.kind {
            case .expense:
                if purchase.accountID == accountID { balance -= Int128(purchase.total) }
                for payment in purchase.repayments where payment.accountID == accountID {
                    balance += Int128(payment.creditedAmount ?? payment.amount)
                }
            case .income:
                if purchase.accountID == accountID { balance += Int128(purchase.total) }
            case .transfer:
                if purchase.accountID == accountID { balance -= Int128(purchase.total) }
                if purchase.destinationAccountID == accountID {
                    balance += Int128(purchase.destinationTotal ?? purchase.total)
                }
            }
        }
        return Int64(clamping: balance)
    }

    private func rateToBase(from currency: String) -> Double {
        guard currency != currencyCode else { return 1.0 }
        if let custom = exchangeRates[currency], custom.isFinite, custom > 0 {
            return custom
        }
        return Self.defaultRate(from: currency, to: currencyCode)
    }

    public func rate(from source: String, to target: String) -> Double {
        guard source != target else { return 1.0 }
        if target == currencyCode { return rateToBase(from: source) }
        if source == currencyCode { return 1.0 / rateToBase(from: target) }
        return rateToBase(from: source) / rateToBase(from: target)
    }

    public func convert(_ cents: Int64, from source: String, to target: String) -> Int64 {
        guard source != target, cents != 0 else { return cents }
        let fxRate = rate(from: source, to: target)
        guard fxRate.isFinite, fxRate > 0,
              let decimalRate = Decimal(string: String(fxRate), locale: Locale(identifier: "en_US_POSIX")) else {
            return cents >= 0 ? .max : .min
        }
        var amount = Decimal(cents) * decimalRate
        guard !amount.isNaN else { return cents >= 0 ? .max : .min }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &amount, 0, .plain)
        if rounded >= Decimal(Int64.max) { return .max }
        if rounded <= Decimal(Int64.min) { return .min }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    package mutating func changeCurrency(_ code: String) throws {
        guard Self.supportedCurrencies.contains(code) else {
            throw LedgerError.invalid("Choose a supported currency.")
        }
        guard code != currencyCode else { return }
        let oldBase = currencyCode
        let newBaseInOldBase = rate(from: code, to: oldBase)
        var rebased: [String: Double] = [:]
        if newBaseInOldBase.isFinite, newBaseInOldBase > 0 {
            for (currency, oldRate) in exchangeRates where currency != code && currency != oldBase {
                let nextRate = oldRate / newBaseInOldBase
                if nextRate.isFinite, nextRate > 0 {
                    rebased[currency] = nextRate
                }
            }
            if exchangeRates[code] != nil {
                let oldBaseInNewBase = 1.0 / newBaseInOldBase
                if oldBaseInNewBase.isFinite, oldBaseInNewBase > 0 {
                    rebased[oldBase] = oldBaseInNewBase
                }
            }
        }
        // Convert while the old base and its custom rates are still in effect.
        budgets = try budgets.map { budget in
            var updated = budget
            updated.limit = convert(budget.limit, from: oldBase, to: code)
            guard Budget.allowedLimits.contains(updated.limit) else {
                throw LedgerError.invalid("A budget would fall outside the supported range in \(code). Adjust its limit first.")
            }
            updated.revision = UUID()
            return updated
        }
        currencyCode = code
        exchangeRates = rebased
    }

    package mutating func setExchangeRate(_ rate: Double, for currency: String) throws {
        guard Self.supportedCurrencies.contains(currency) else {
            throw LedgerError.invalid("Choose a supported currency.")
        }
        guard rate.isFinite, rate > 0 else {
            throw LedgerError.invalid("Enter a positive exchange rate.")
        }
        if currency == currencyCode {
            guard rate == 1.0 else {
                throw LedgerError.invalid("Base currency exchange rate must be 1.")
            }
            exchangeRates.removeValue(forKey: currency)
            return
        }
        exchangeRates[currency] = rate
    }

    package mutating func resetExchangeRate(for currency: String) {
        exchangeRates.removeValue(forKey: currency)
    }

    private static func validateMonthStartDay(_ day: Int) throws {
        guard (1...28).contains(day) else {
            throw LedgerError.invalid("Choose a month start day between 1 and 28.")
        }
    }

    package mutating func setMonthStartDay(_ day: Int) throws {
        try Self.validateMonthStartDay(day)
        monthStartDay = day
    }

    package func validate() throws {
        try Self.validateMonthStartDay(monthStartDay)
        try CategoryGroupDefinition.validate(categories)
        guard Self.supportedCurrencies.contains(currencyCode) else { throw LedgerError.invalid("Choose a supported currency.") }
        for (code, rate) in exchangeRates {
            guard Self.supportedCurrencies.contains(code), rate.isFinite, rate > 0 else {
                throw LedgerError.invalid("Check the configured exchange rates.")
            }
            if code == currencyCode {
                guard rate == 1.0 else {
                    throw LedgerError.invalid("Base currency exchange rate must be 1.")
                }
            }
        }
        guard accounts.isEmpty || !activeAccounts.isEmpty else {
            throw LedgerError.invalid("Keep at least one active account.")
        }
        var names = Set<String>()
        var ids = retiredIDs
        try Budget.validate(budgets, categories: categories, ids: &ids)
        for account in accounts {
            if let suffix = account.last4, !(1...4).contains(suffix.count) || !suffix.allSatisfy({ $0.isLetter || $0.isNumber }) {
                throw LedgerError.invalid("Enter up to four letters or digits for the account ending.")
            }
            if !account.isDeleted {
                guard names.insert(account.name.trimmed.lowercased()).inserted else {
                    throw LedgerError.invalid("Choose a different name for this account.")
                }
            }
            guard ids.insert(account.id).inserted, !account.name.trimmed.isEmpty,
                  (-moneyLimit...moneyLimit).contains(account.openingBalance) else {
                throw LedgerError.invalid("Check the account name, unique ID and opening balance.")
            }
            guard Self.supportedCurrencies.contains(account.currencyCode) else {
                throw LedgerError.invalid("Choose a supported currency for this account.")
            }
        }
        let accountIDs = Set(accounts.map(\.id))
        let accountKinds = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.kind) })
        let accountCurrencies = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.currencyCode) })
        let activeIDs = Set(activeAccounts.map(\.id))
        for valuation in investmentValuations {
            try valuation.validate(accountKinds: accountKinds, ids: &ids)
        }
        for schedule in schedules {
            try schedule.validate(accounts: schedule.isActive ? activeIDs : accountIDs,
                                  currencies: accountCurrencies, ids: &ids)
        }
        var charges: Int128 = 0
        for purchase in purchases {
            try purchase.validate(accounts: accountIDs, ids: &ids)
            let purchaseCurrency = accountCurrencies[purchase.accountID]
            if purchase.kind == .transfer,
               let destID = purchase.destinationAccountID,
               purchaseCurrency != accountCurrencies[destID] {
                guard purchase.destinationTotal != nil else {
                    throw LedgerError.invalid("Enter the destination amount for a cross-currency transfer.")
                }
            }
            for payment in purchase.repayments where accountCurrencies[payment.accountID] != purchaseCurrency {
                guard payment.creditedAmount != nil else {
                    throw LedgerError.invalid("Enter the credited amount for a cross-currency repayment.")
                }
            }
            charges += Int128(max(purchase.total, purchase.destinationTotal ?? 0))
        }
        guard charges <= Self.chargeLimitAllowingForOpeningBalance else {
            throw LedgerError.invalid("The ledger is too large to calculate balances safely.")
        }
    }

    package mutating func saveBudget(_ budget: Budget) throws {
        guard let index = budgets.firstIndex(where: { $0.id == budget.id }) else {
            guard !retiredIDs.contains(budget.id) else { throw LedgerError.staleEdit }
            budgets.append(budget)
            return
        }
        guard budgets[index] != budget else { return }
        guard budgets[index].revision == budget.revision else { throw LedgerError.staleEdit }
        budgets[index] = budget
        budgets[index].revision = UUID()
    }

    package mutating func deleteBudget(id: UUID) throws {
        guard let index = budgets.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        budgets.remove(at: index)
        retiredIDs.insert(id)
    }

    package mutating func saveInvestmentValuation(_ valuation: InvestmentValuation) throws {
        guard let account = accounts.first(where: { $0.id == valuation.accountID && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard account.kind == .investment else {
            throw LedgerError.invalid("Valuations can only be recorded on investment accounts.")
        }
        guard let index = investmentValuations.firstIndex(where: { $0.id == valuation.id }) else {
            guard !retiredIDs.contains(valuation.id) else { throw LedgerError.staleEdit }
            investmentValuations.append(valuation)
            return
        }
        guard investmentValuations[index] != valuation else { return }
        guard investmentValuations[index].revision == valuation.revision,
              investmentValuations[index].accountID == valuation.accountID else {
            throw LedgerError.staleEdit
        }
        investmentValuations[index] = valuation
        investmentValuations[index].revision = UUID()
    }

    package mutating func deleteInvestmentValuation(id: UUID) throws {
        guard let index = investmentValuations.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        investmentValuations.remove(at: index)
        retiredIDs.insert(id)
    }

    package mutating func save(_ account: Account) throws {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else {
            accounts.append(account)
            return
        }
        guard !accounts[index].isDeleted else { throw LedgerError.unknownAccount }
        guard accounts[index] != account else { return }
        guard accounts[index].revision == account.revision else { throw LedgerError.staleEdit }
        if accounts[index].currencyCode != account.currencyCode, hasActivity(for: account.id) {
            throw LedgerError.invalid("This account’s currency is in use by transactions, repayments, schedules or investment valuations.")
        }
        if accounts[index].kind == .investment, account.kind != .investment, hasInvestmentValuations(for: account.id) {
            throw LedgerError.invalid("Remove investment valuations before changing this account’s type.")
        }
        accounts[index] = account
        accounts[index].revision = UUID()
    }

    package mutating func setAccountArchived(_ archived: Bool, id: UUID) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard accounts[index].isArchived != archived else { return }
        guard !archived || canArchiveAccount(id: id) else {
            throw LedgerError.invalid("Keep at least one active account.")
        }
        accounts[index].isArchived = archived
        accounts[index].revision = UUID()
        if archived { pauseSchedules(using: id) }
    }

    package mutating func reorderAccounts(ids: [UUID]) throws {
        let indices = accounts.indices.filter { !accounts[$0].isDeleted && !accounts[$0].isArchived }
        let byID = Dictionary(uniqueKeysWithValues: indices.map { (accounts[$0].id, accounts[$0]) })
        guard ids.count == indices.count, Set(ids) == Set(byID.keys) else {
            throw LedgerError.invalid("Include each active account exactly once.")
        }
        for (index, id) in zip(indices, ids) {
            if let account = byID[id] { accounts[index] = account }
        }
    }

    package mutating func deleteAccount(id: UUID) throws {
        guard let index = accounts.firstIndex(where: { $0.id == id && !$0.isDeleted }) else {
            throw LedgerError.unknownAccount
        }
        guard canDeleteAccount(id: id) else {
            throw LedgerError.invalid("Keep at least one active account.")
        }
        accounts[index].isDeleted = true
        accounts[index].revision = UUID()
        pauseSchedules(using: id)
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
                old.date != purchase.date ||
                old.originalCurrency != purchase.originalCurrency ||
                old.originalTotal != purchase.originalTotal ||
                old.exchangeRate != purchase.exchangeRate ||
                old.destinationTotal != purchase.destinationTotal
            let updatedShareIDs = Set(purchase.shares.map(\.id))
            let removedRepaidFriend = old.repayments.contains { !updatedShareIDs.contains($0.shareID) }
            if lockedFieldChanged || removedRepaidFriend {
                throw old.paymentBlock
            }
        }
        purchases[index] = purchase
        purchases[index].scheduledOccurrence = old.scheduledOccurrence
        purchases[index].revision = UUID()
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = purchases.firstIndex(where: { $0.id == id }) else { throw LedgerError.unknownPurchase }
        return index
    }

    package mutating func clearTransactions() {
        retiredIDs.formUnion(purchases.map(\.id))
        purchases.removeAll()
        retiredIDs.formUnion(investmentValuations.map(\.id))
        investmentValuations.removeAll()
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

extension Ledger {
    public func purchaseCount(usingCategoryPrefix parent: String, kind: Purchase.Kind) -> Int {
        purchases.count { $0.kind == kind && ($0.category == parent || $0.category.hasPrefix(parent + "/")) }
    }

    public func purchaseCount(usingExactCategory path: String, kind: Purchase.Kind) -> Int {
        purchases.count { $0.kind == kind && $0.category == path }
    }

    public func scheduleCount(usingCategoryPrefix parent: String, kind: Purchase.Kind) -> Int {
        schedules.count { $0.kind == kind && ($0.category == parent || $0.category.hasPrefix(parent + "/")) }
    }

    private func groupIndex(_ id: UUID) throws -> Int {
        guard let index = categories.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        return index
    }

    private mutating func setGroups(_ groups: [CategoryGroupDefinition]) throws {
        try CategoryGroupDefinition.validate(groups)
        categories = groups
    }

    private mutating func cascade(_ change: CategoryChange) -> CategoryChange {
        guard change.source != change.destination else { return change }
        var change = change
        for index in purchases.indices where purchases[index].kind == change.kind {
            let old = purchases[index].category
            change.apply(to: &purchases[index])
            if purchases[index].category != old {
                let revision = UUID()
                change.revisions[purchases[index].id] = (purchases[index].revision, revision)
                purchases[index].revision = revision
            }
        }
        for index in schedules.indices where schedules[index].kind == change.kind {
            let old = schedules[index].category
            guard let updated = change.replacement(for: old) else { continue }
            schedules[index].category = updated
            if schedules[index].title == old { schedules[index].title = updated }
            schedules[index].revision = UUID()
        }
        return change
    }

    package mutating func addCategoryGroup(_ group: CategoryGroupDefinition) throws {
        try setGroups(categories + [group])
    }

    package mutating func updateCategoryGroup(id: UUID, name: String, icon: String) throws -> CategoryChange {
        let index = try groupIndex(id)
        let group = categories[index]
        var groups = categories
        groups[index].name = name.trimmed
        groups[index].icon = icon.trimmed
        try setGroups(groups)
        if group.kind == .expense, group.name != groups[index].name,
           let budget = budgets.firstIndex(where: { $0.category?.lowercased() == group.name.lowercased() }) {
            budgets[budget].category = groups[index].name
            budgets[budget].revision = UUID()
        }
        return cascade(CategoryChange(kind: group.kind, source: group.name, destination: name.trimmed, preserveChildren: true))
    }

    package mutating func addSubcategory(_ name: String, toGroupID id: UUID) throws {
        var groups = categories
        groups[try groupIndex(id)].subcategories.append(name.trimmed)
        try setGroups(groups)
    }

    package mutating func renameSubcategory(from old: String, to name: String, inGroupID id: UUID) throws -> CategoryChange {
        let index = try groupIndex(id)
        let group = categories[index]
        guard let child = group.subcategories.firstIndex(of: old) else { throw LedgerError.staleEdit }
        var groups = categories
        groups[index].subcategories[child] = name.trimmed
        try setGroups(groups)
        return cascade(CategoryChange(kind: group.kind, source: group.name + "/" + old,
                                      destination: group.name + "/" + name.trimmed))
    }

    package mutating func deleteSubcategory(_ name: String, inGroupID id: UUID, replacement: String? = nil) throws -> CategoryChange {
        let index = try groupIndex(id)
        let group = categories[index]
        guard let child = group.subcategories.firstIndex(of: name) else { throw LedgerError.staleEdit }
        var groups = categories
        groups[index].subcategories.remove(at: child)
        return try removePath(group.name + "/" + name, kind: group.kind, remaining: groups,
                              replacement: replacement ?? group.name)
    }

    package mutating func deleteCategoryGroup(id: UUID, replacement: String? = nil) throws -> CategoryChange {
        var groups = categories
        let group = groups.remove(at: try groupIndex(id))
        let change = try removePath(group.name, kind: group.kind, remaining: groups, replacement: replacement)
        if group.kind == .expense,
           let budget = budgets.first(where: { $0.category?.lowercased() == group.name.lowercased() }) {
            try deleteBudget(id: budget.id)
        }
        return change
    }

    private mutating func removePath(_ path: String, kind: Purchase.Kind, remaining: [CategoryGroupDefinition],
                                     replacement: String?) throws -> CategoryChange {
        let choices = remaining.filter { $0.kind == kind }.flatMap(\.paths)
        guard let first = choices.first else { throw LedgerError.invalid("Keep at least one category of this kind.") }
        let destination = replacement?.trimmed ?? first
        guard choices.contains(destination),
              replacement != nil || (purchaseCount(usingCategoryPrefix: path, kind: kind) == 0 &&
                                     scheduleCount(usingCategoryPrefix: path, kind: kind) == 0) else {
            throw LedgerError.invalid("Choose another category for the affected transactions or schedules.")
        }
        try setGroups(remaining)
        return cascade(CategoryChange(kind: kind, source: path, destination: destination))
    }

    package mutating func reorderCategoryGroups(kind: Purchase.Kind, ids: [UUID]) throws {
        let indices = categories.indices.filter { categories[$0].kind == kind }
        let groups = Dictionary(uniqueKeysWithValues: indices.map { (categories[$0].id, categories[$0]) })
        guard kind != .transfer, ids.count == indices.count, Set(ids) == Set(groups.keys) else {
            throw LedgerError.invalid("Include each category exactly once.")
        }
        for (index, group) in zip(indices, ids.compactMap({ groups[$0] })) {
            categories[index] = group
        }
    }

    package mutating func reorderSubcategories(_ subcategories: [String], inGroupID id: UUID) throws {
        let index = try groupIndex(id)
        let current = categories[index].subcategories
        guard subcategories.count == current.count, Set(subcategories) == Set(current) else {
            throw LedgerError.invalid("Include each subcategory exactly once.")
        }
        categories[index].subcategories = subcategories
    }
}

extension Ledger {
    private mutating func pauseSchedules(using accountID: UUID) {
        for index in schedules.indices where schedules[index].isActive &&
            (schedules[index].accountID == accountID || schedules[index].destinationAccountID == accountID) {
            schedules[index].isActive = false
            schedules[index].revision = UUID()
        }
    }

    package mutating func saveSchedule(_ schedule: RecurringSchedule, calendar: Calendar = .current) throws {
        var draft = schedule
        guard draft.nextDueDate.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Enter a valid next due date.")
        }
        if let index = schedules.firstIndex(where: { $0.id == draft.id }) {
            let current = schedules[index]
            guard current != draft else { return }
            guard draft.revision == current.revision, draft.handledOccurrenceKeys == current.handledOccurrenceKeys,
                  draft.completedInstallments == current.completedInstallments else { throw LedgerError.staleEdit }
            if draft.nextDueDate != current.nextDueDate,
               let last = current.handledOccurrenceKeys.max(),
               draft.occurrenceKey(for: draft.nextDueDate, calendar: calendar) <= last {
                throw LedgerError.invalid("Choose a date after the last posted or skipped occurrence.")
            }
            draft.revision = UUID()
            schedules[index] = draft
        } else {
            guard !retiredIDs.contains(draft.id) else { throw LedgerError.staleEdit }
            schedules.append(draft)
        }
    }

    package mutating func deleteSchedule(id: UUID) throws {
        guard let index = schedules.firstIndex(where: { $0.id == id }) else { throw LedgerError.staleEdit }
        schedules.remove(at: index)
        retiredIDs.insert(id)
    }

    private func scheduleIndex(_ id: UUID, occurrenceDate: Date, calendar: Calendar) throws -> (Int, String) {
        guard let index = schedules.firstIndex(where: { $0.id == id }),
              occurrenceDate.timeIntervalSinceReferenceDate.isFinite else { throw LedgerError.staleEdit }
        let schedule = schedules[index]
        let key = schedule.occurrenceKey(for: occurrenceDate, calendar: calendar)
        guard schedule.handledOccurrenceKeys.contains(key) ||
                (schedule.isActive && !schedule.isFinished(calendar: calendar) &&
                 calendar.isDate(occurrenceDate, inSameDayAs: schedule.nextDueDate)) else {
            throw LedgerError.staleEdit
        }
        return (index, key)
    }

    package mutating func postDueOccurrence(
        scheduleID: UUID, occurrenceDate: Date, overrideAmount: Int64? = nil,
        overrideDestinationAmount: Int64? = nil, overrideDate: Date? = nil, calendar: Calendar = .current
    ) throws -> Purchase {
        let (index, key) = try scheduleIndex(scheduleID, occurrenceDate: occurrenceDate, calendar: calendar)
        let schedule = schedules[index]
        let occurrence = "\(scheduleID.uuidString)/\(key)"
        if schedule.handledOccurrenceKeys.contains(key) {
            // A skipped occurrence or a deleted posting must never be recreated.
            guard let posted = purchases.first(where: { $0.scheduledOccurrence == occurrence }) else {
                throw LedgerError.staleEdit
            }
            return posted
        }
        let amount = overrideAmount ?? schedule.amount
        let credit = overrideDestinationAmount ?? schedule.destinationAmount
        let date = overrideDate ?? schedule.nextDueDate
        guard (1...moneyLimit).contains(amount), date.timeIntervalSinceReferenceDate.isFinite else {
            throw LedgerError.invalid("Check the transaction amount and date.")
        }
        if let credit {
            guard schedule.destinationAmount != nil, (1...moneyLimit).contains(credit) else {
                throw LedgerError.invalid("Check the destination amount for this transfer.")
            }
        }
        var purchase = Purchase(
            kind: schedule.kind, title: schedule.title, category: schedule.category, accountID: schedule.accountID,
            destinationAccountID: schedule.destinationAccountID, total: amount, date: date,
            exchangeRate: credit.map { Double($0) / Double(amount) }, destinationTotal: credit
        )
        purchase.scheduledOccurrence = occurrence
        try schedules[index].advance(key: key, posted: true, calendar: calendar)
        purchases.append(purchase)
        return purchase
    }

    package mutating func skipDueOccurrence(
        scheduleID: UUID, occurrenceDate: Date, calendar: Calendar = .current
    ) throws {
        let (index, key) = try scheduleIndex(scheduleID, occurrenceDate: occurrenceDate, calendar: calendar)
        guard !schedules[index].handledOccurrenceKeys.contains(key) else { return }
        try schedules[index].advance(key: key, posted: false, calendar: calendar)
    }

    package mutating func processAutoPostSchedules(asOf date: Date, calendar: Calendar) throws -> [Purchase] {
        var posted: [Purchase] = []
        // Bound a single catch-up pass even for an imported, decades-old weekly plan.
        for index in schedules.indices where schedules[index].autoPost {
            while schedules[index].isActive && posted.count < 500 {
                let due = schedules[index].nextDueDate
                guard calendar.compare(due, to: date, toGranularity: .day) != .orderedDescending,
                      !schedules[index].isFinished(calendar: calendar) else { break }
                let purchase = try postDueOccurrence(scheduleID: schedules[index].id, occurrenceDate: due, calendar: calendar)
                guard schedules[index].nextDueDate > due else { throw LedgerError.staleEdit }
                posted.append(purchase)
            }
        }
        return posted
    }
}
