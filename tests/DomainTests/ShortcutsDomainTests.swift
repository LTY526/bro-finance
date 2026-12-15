@testable import Domain
import Foundation
import Testing

@Test func accountDisplayAtShortcutDefaultsAndLegacyDecodeCompatibility() throws {
    let bank = Account(name: "Bank", kind: .bank)
    #expect(bank.displayAtShortcut == true)

    let hidden = Account(name: "Secret", kind: .savings, displayAtShortcut: false)
    #expect(hidden.displayAtShortcut == false)

    let ledger = Ledger(accounts: [bank, hidden])
    #expect(ledger.shortcutVisibleAccounts == [bank])
    #expect(ledger.defaultShortcutAccountID == nil)

    // Round-trip preserves displayAtShortcut and defaultShortcutAccountID
    let data = try JSONEncoder().encode(ledger)
    let decoded = try JSONDecoder().decode(Ledger.self, from: data)
    #expect(decoded == ledger)
    #expect(decoded.accounts[0].displayAtShortcut == true)
    #expect(decoded.accounts[1].displayAtShortcut == false)

    // Legacy v1 JSON without displayAtShortcut or defaultShortcutAccountID decodes cleanly
    let legacyAccountJSON = """
    {
        "id": "\(bank.id.uuidString)",
        "name": "Legacy Bank",
        "kind": "bank",
        "openingBalance": 5000,
        "currencyCode": "USD",
        "isDeleted": false,
        "isArchived": false
    }
    """
    let decodedLegacy = try JSONDecoder().decode(Account.self, from: Data(legacyAccountJSON.utf8))
    #expect(decodedLegacy.displayAtShortcut == true)
}

@Test func defaultShortcutAccountValidatesAndResetsOnDisableArchiveDelete() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let wallet = Account(name: "Wallet", kind: .wallet)
    let hidden = Account(name: "Hidden", kind: .cash, displayAtShortcut: false)
    let archived = Account(name: "Archived", kind: .savings, isArchived: true)
    let deleted = Account(name: "Deleted", kind: .creditCard, isDeleted: true)

    var ledger = Ledger(accounts: [bank, wallet, hidden, archived, deleted])
    try ledger.validate()
    #expect(ledger.shortcutVisibleAccounts == [bank, wallet])

    // Setting valid default succeeds
    try ledger.setDefaultShortcutAccount(bank.id)
    #expect(ledger.defaultShortcutAccountID == bank.id)
    try ledger.validate()

    // Setting disabled, archived, deleted, or unknown default fails
    #expect(throws: LedgerError.self) { try ledger.setDefaultShortcutAccount(hidden.id) }
    #expect(throws: LedgerError.self) { try ledger.setDefaultShortcutAccount(archived.id) }
    #expect(throws: LedgerError.self) { try ledger.setDefaultShortcutAccount(deleted.id) }
    #expect(throws: LedgerError.self) { try ledger.setDefaultShortcutAccount(UUID()) }

    // Invalid defaultShortcutAccountID constructed directly fails validate()
    let invalidHiddenDefault = Ledger(accounts: [bank, hidden], defaultShortcutAccountID: hidden.id)
    #expect(throws: LedgerError.self) { try invalidHiddenDefault.validate() }
    let invalidArchivedDefault = Ledger(accounts: [bank, archived], defaultShortcutAccountID: archived.id)
    #expect(throws: LedgerError.self) { try invalidArchivedDefault.validate() }

    // Disabling displayAtShortcut resets defaultShortcutAccountID -> nil
    try ledger.setAccountDisplayAtShortcut(false, id: bank.id)
    #expect(ledger.defaultShortcutAccountID == nil)
    #expect(ledger.shortcutVisibleAccounts == [wallet])
    try ledger.validate()

    // Re-enable bank, set default, then disable via save(_ account:) -> resets to nil
    try ledger.setAccountDisplayAtShortcut(true, id: bank.id)
    try ledger.setDefaultShortcutAccount(bank.id)
    var editedBank = try #require(ledger.accounts.first(where: { $0.id == bank.id }))
    editedBank.displayAtShortcut = false
    try ledger.save(editedBank)
    #expect(ledger.defaultShortcutAccountID == nil)

    // Archiving the default account resets defaultShortcutAccountID -> nil
    try ledger.setDefaultShortcutAccount(wallet.id)
    #expect(ledger.defaultShortcutAccountID == wallet.id)
    try ledger.setAccountArchived(true, id: wallet.id)
    #expect(ledger.defaultShortcutAccountID == nil)
    try ledger.validate()

    // Deleting the default account resets defaultShortcutAccountID -> nil
    try ledger.setAccountDisplayAtShortcut(true, id: bank.id)
    try ledger.setAccountArchived(false, id: wallet.id)
    try ledger.setDefaultShortcutAccount(bank.id)
    try ledger.deleteAccount(id: bank.id)
    #expect(ledger.defaultShortcutAccountID == nil)
    try ledger.validate()
}

@Test func uncategorizedCategoryIsReservedInCategoryValidation() throws {
    let bank = Account(name: "Bank", kind: .bank)
    var ledger = Ledger(accounts: [bank])

    for reservedName in ["Uncategorized", "uncategorized", "UNCATEGORIZED", " Uncategorized "] {
        let badGroup = CategoryGroupDefinition(kind: .expense, name: reservedName, icon: "questionmark.circle")
        #expect(throws: LedgerError.self) {
            try ledger.addCategoryGroup(badGroup)
        }
        let badIncomeGroup = CategoryGroupDefinition(kind: .income, name: reservedName, icon: "questionmark.circle")
        #expect(throws: LedgerError.self) {
            try ledger.addCategoryGroup(badIncomeGroup)
        }
    }

    let foodGroup = try #require(ledger.categories.first(where: { $0.name == "Food" }))
    #expect(throws: LedgerError.self) {
        try ledger.addSubcategory("Uncategorized", toGroupID: foodGroup.id)
    }
    #expect(throws: LedgerError.self) {
        try ledger.addSubcategory("uncategorized", toGroupID: foodGroup.id)
    }

    // Purchase with Uncategorized is valid for expense and income
    let expense = Purchase(
        kind: .expense,
        title: "Quick coffee",
        category: Purchase.uncategorizedCategory,
        accountID: bank.id,
        total: 550,
        date: .now
    )
    let income = Purchase(
        kind: .income,
        title: "Misc cash",
        category: Purchase.uncategorizedCategory,
        accountID: bank.id,
        total: 1000,
        date: .now
    )
    #expect(expense.isUncategorized)
    #expect(income.isUncategorized)
    try ledger.save(expense)
    try ledger.save(income)
    try ledger.validate()
}

@Test func canonicalCategoryMatchesCaseInsensitivelyAndDefaultsToUncategorized() {
    let ledger = Ledger()
    #expect(ledger.canonicalCategory(for: nil) == Purchase.uncategorizedCategory)
    #expect(ledger.canonicalCategory(for: "   ") == Purchase.uncategorizedCategory)
    #expect(ledger.canonicalCategory(for: "uncategorized") == Purchase.uncategorizedCategory)
    #expect(ledger.canonicalCategory(for: "food") == "Food")
    #expect(ledger.canonicalCategory(for: "FOOD/LUNCH") == "Food/Lunch")
    #expect(ledger.canonicalCategory(for: "coffee") == "Food/Coffee")
    #expect(ledger.canonicalCategory(for: "food / dinner") == "Food/Dinner")
    #expect(ledger.canonicalCategory(for: "salary", kind: .income) == "Salary")
    #expect(ledger.canonicalCategory(for: "Custom Tag") == "Custom Tag")
    #expect(ledger.canonicalCategory(for: "food/brunch") == "Food/brunch")
    #expect(ledger.canonicalCategory(for: "/Food") == "Food")
    #expect(ledger.canonicalCategory(for: "Uncategorized/Sub") == Purchase.uncategorizedCategory)
}
