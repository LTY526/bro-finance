import Domain
import Foundation
import Testing

@Test func monthlyBudgetsRoundTripWithDistinctScopes() throws {
    #expect(Ledger().budgets.isEmpty)
    let overall = Budget(limit: 2_000_00)
    let food = Budget(category: "Food", limit: 500_00)
    #expect(overall.category == nil)
    #expect(overall.id != food.id)
    let ledger = Ledger(budgets: [overall, food])
    let data = try JSONEncoder().encode(ledger)
    #expect(try JSONDecoder().decode(Ledger.self, from: data) == ledger)
}

@Test func budgetLimitRangeUsesPositiveMinorUnits() {
    #expect(Budget.allowedLimits.contains(1))
    #expect(Budget.allowedLimits.contains(1_000_000_000_000))
    #expect(!Budget.allowedLimits.contains(0))
    #expect(!Budget.allowedLimits.contains(-1))
    #expect(!Budget.allowedLimits.contains(1_000_000_000_001))
}
