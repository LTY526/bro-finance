import Domain
import Foundation
import Testing

@Test func categoryDefaultsAndPersistence() throws {
    let ledger = Ledger()
    #expect(ledger == Ledger())
    #expect(ledger.categories.count == 16)
    #expect(Set(ledger.categories.map(\.id)).count == 16)
    let group = CategoryGroupDefinition(kind: .income, name: "  Projects ", icon: " star ", subcategories: [" Dev "])
    #expect(group.paths == ["Projects", "Projects/Dev"])
    #expect(group.icon == "star")
    let custom = Ledger(categories: [group] + ledger.categories)
    let data = try JSONEncoder().encode(custom)
    #expect(try JSONDecoder().decode(Ledger.self, from: data) == custom)
}

@Test func categoryCountsRespectPathBoundariesAndKind() {
    let account = Account(name: "Cash", kind: .cash)
    let purchases = ["Car", "Car/Fuel", "Car/Fuel", "Cargo", "Car/Fuel card"].map {
        Purchase(title: "Trip", category: $0, accountID: account.id, total: 100, date: .now)
    }
    let income = Purchase(kind: .income, title: "Refund", category: "Car/Fuel",
                          accountID: account.id, total: 100, date: .now)
    let ledger = Ledger(accounts: [account], purchases: purchases + [income])
    #expect(ledger.purchaseCount(usingCategoryPrefix: "Car", kind: .expense) == 4)
    #expect(ledger.purchaseCount(usingExactCategory: "Car/Fuel", kind: .expense) == 2)
    #expect(ledger.purchaseCount(usingCategoryPrefix: "Car", kind: .income) == 1)
}
