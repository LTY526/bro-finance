import Domain
import Testing
@testable import BroFinance

@Test func categoryCatalogFormatAndParse() {
    #expect(CategoryCatalog.format(parent: "Transportation", sub: "Bus") == "Transportation/Bus")
    #expect(CategoryCatalog.format(parent: "Transportation", sub: nil) == "Transportation")
    #expect(CategoryCatalog.format(parent: "Transportation", sub: "") == "Transportation")
    #expect(CategoryCatalog.format(parent: "Transportation", sub: "   ") == "Transportation")
    #expect(CategoryCatalog.format(parent: " Food ", sub: " Coffee ") == "Food/Coffee")

    let parsedSub = CategoryCatalog.parse("Transportation/Bus")
    #expect(parsedSub.parent == "Transportation")
    #expect(parsedSub.sub == "Bus")

    let parsedParent = CategoryCatalog.parse("Transportation")
    #expect(parsedParent.parent == "Transportation")
    #expect(parsedParent.sub == nil)

    let parsedTrailingSlash = CategoryCatalog.parse("Transportation/")
    #expect(parsedTrailingSlash.parent == "Transportation")
    #expect(parsedTrailingSlash.sub == nil)

    let parsedWhitespace = CategoryCatalog.parse("  Food / Lunch  ")
    #expect(parsedWhitespace.parent == "Food")
    #expect(parsedWhitespace.sub == "Lunch")
}

@Test func categoryCatalogIconLookup() {
    #expect(CategoryCatalog.icon(for: "Transportation") == "car.fill")
    #expect(CategoryCatalog.icon(for: "Transportation/Bus") == "bus.fill")
    #expect(CategoryCatalog.icon(for: "Transportation/UnknownSub") == "car.fill")
    #expect(CategoryCatalog.icon(for: "Food/Groceries") == "basket.fill")
    #expect(CategoryCatalog.icon(for: "Food") == "fork.knife")
    #expect(CategoryCatalog.icon(for: "Software/AI") == "sparkles")
    #expect(CategoryCatalog.icon(for: "Salary") == "banknote.fill")
    #expect(CategoryCatalog.icon(for: "Transfer") == "arrow.left.arrow.right")
    #expect(CategoryCatalog.icon(for: "Unknown/Custom") == "tag.fill")
    #expect(CategoryCatalog.icon(for: "Unrecognized") == "tag.fill")

    // Legacy v0.1 category names remain supported
    #expect(CategoryCatalog.icon(for: "Groceries") == "basket.fill")
    #expect(CategoryCatalog.icon(for: "Transport") == "car.fill")
    #expect(CategoryCatalog.icon(for: "Shopping") == "bag.fill")
    #expect(CategoryCatalog.icon(for: "Travel") == "airplane")
}

@Test func categoryCatalogGroupsAndExpenseCategoryDelegation() {
    let expenseNames = CategoryCatalog.groups(for: .expense).map(\.name)
    #expect(expenseNames == [
        "Food", "Transportation", "Apparel", "Health", "Home",
        "Bills", "Entertainment", "Software", "Gift", "Other"
    ])
    #expect(ExpenseCategory.names == expenseNames)
    #expect(ExpenseCategory.icon(for: "Transportation/Bus") == CategoryCatalog.icon(for: "Transportation/Bus"))
    #expect(ExpenseCategory.icon(for: "Transportation") == CategoryCatalog.icon(for: "Transportation"))

    let food = CategoryCatalog.groups(for: .expense).first { $0.name == "Food" }
    #expect(food?.subcategories == ["Breakfast", "Lunch", "Dinner", "Coffee", "Snacks", "Groceries"])

    let transportation = CategoryCatalog.groups(for: .expense).first { $0.name == "Transportation" }
    #expect(transportation?.subcategories == ["Bus", "Subway", "Taxi", "Car", "Plane", "Parking"])

    let incomeNames = CategoryCatalog.groups(for: .income).map(\.name)
    #expect(incomeNames == ["Salary", "Bonus", "Allowance", "Dividend", "Refund", "Other"])
    #expect(CategoryCatalog.groups(for: .income).allSatisfy { $0.subcategories.isEmpty })

    #expect(CategoryCatalog.groups(for: .transfer).map(\.name) == ["Transfer"])
}

@Test func catalogUsesLedgerOrderAndKindSpecificSymbols() {
    let ledger = Ledger(categories: [
        .init(kind: .expense, name: "Other", icon: "pawprint.fill", subcategories: ["Vet"]),
        .init(kind: .income, name: "Other", icon: "star.fill"),
        .init(kind: .expense, name: "Transportation", icon: "bicycle", subcategories: ["Subway", "Grab"])
    ])
    #expect(CategoryCatalog.groups(for: .expense, in: ledger).map(\.name) == ["Other", "Transportation"])
    #expect(CategoryCatalog.icon(for: "Other", in: ledger, kind: .income) == "star.fill")
    #expect(CategoryCatalog.icon(for: "Other/Vet", in: ledger) == "pawprint.fill")
    #expect(CategoryCatalog.icon(for: "Transportation", in: ledger) == "bicycle")
    #expect(CategoryCatalog.icon(for: "Transportation/Grab", in: ledger) == "bicycle")
    #expect(CategoryCatalog.icon(for: "Transportation/Subway", in: ledger) == "tram.fill")
}
