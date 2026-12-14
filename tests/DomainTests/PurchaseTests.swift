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

@Test func personalShareIsZeroForIncomeAndTransfer() {
    let source = UUID()
    let destination = UUID()
    let income = Purchase(kind: .income, title: "Paycheck", category: "Salary",
                          accountID: source, total: 250_000, date: .now)
    let transfer = Purchase(kind: .transfer, title: "Card payoff", category: "Transfer",
                            accountID: source, destinationAccountID: destination,
                            total: 50_000, date: .now)
    #expect(income.personalShare == 0)
    #expect(transfer.personalShare == 0)
}

@Test func backwardsCompatibleDecodingDefaultsToExpense() throws {
    let id = UUID()
    let accountID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    struct LegacyPurchase: Encodable {
        let id: UUID
        let title: String
        let category: String
        let accountID: UUID
        let total: Int64
        let date: Date
        let shares: [Share]
        let repayments: [Repayment]
    }
    let data = try JSONEncoder().encode(LegacyPurchase(
        id: id, title: "Bus fare", category: "Transportation/Bus", accountID: accountID,
        total: 350, date: date, shares: [], repayments: []
    ))
    let decoded = try JSONDecoder().decode(Purchase.self, from: data)
    #expect(decoded.id == id)
    #expect(decoded.kind == .expense)
    #expect(decoded.destinationAccountID == nil)
    #expect(decoded.category == "Transportation/Bus")
    #expect(decoded.total == 350)
}

@Test func incomeAndTransferRoundTripCodable() throws {
    let bankID = UUID()
    let savingsID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_500)
    let income = Purchase(kind: .income, title: "Bonus", category: "Bonus",
                          accountID: bankID, total: 100_000, date: date)
    let transfer = Purchase(kind: .transfer, title: "Move to savings", category: "Transfer",
                            accountID: bankID, destinationAccountID: savingsID,
                            total: 40_000, date: date)
    let encoded = try JSONEncoder().encode([income, transfer])
    let decoded = try JSONDecoder().decode([Purchase].self, from: encoded)
    #expect(decoded == [income, transfer])
    #expect(decoded[0].kind == .income)
    #expect(decoded[0].destinationAccountID == nil)
    #expect(decoded[1].kind == .transfer)
    #expect(decoded[1].destinationAccountID == savingsID)
}
