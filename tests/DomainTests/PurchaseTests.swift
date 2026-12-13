import Domain
import Foundation
import Testing

@Test func equalSplits() throws {
    #expect(try Purchase.equalAmounts(total: 10_000, count: 4) == [2500, 2500, 2500, 2500])
    #expect(try Purchase.equalAmounts(total: 10_000, count: 5) == [2000, 2000, 2000, 2000, 2000])
    #expect(try Purchase.equalAmounts(total: 2000, count: 3) == [667, 667, 666])
    for (total, count) in [(Int64.max, Int.max), (.min, 1), (0, 1), (2, 3), (1, 0), (1, -1), (1, .max)] {
        #expect(throws: LedgerError.self) { try Purchase.equalAmounts(total: total, count: count) }
    }
}

@Test func customSplit() {
    var bill = Purchase(title: "Dinner", category: "Food", accountID: UUID(), total: 1000, date: .now)
    #expect(bill.personalShare == 1000)
    bill.shares = [Share(name: "A", amount: 100), Share(name: "B", amount: 650)]
    #expect(bill.personalShare == 250)
    #expect(bill.outstanding == 750)
    bill.total = 750
    #expect(bill.personalShare == 0)
    #expect(bill.remaining(for: UUID()) == 0)
}
