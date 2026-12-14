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
    #expect(income.repaidTotal == 0)
    #expect(income.netCost == 0)
    #expect(income.repaymentSurplus == 0)
    #expect(transfer.personalShare == 0)
    #expect(transfer.repaidTotal == 0)
    #expect(transfer.netCost == 0)
    #expect(transfer.repaymentSurplus == 0)
}

@Test func netCostTracksRepaymentsAndPreservesPersonalShare() {
    let account = UUID()
    let a = Share(name: "A", amount: 2_500)
    let b = Share(name: "B", amount: 2_500)
    let c = Share(name: "C", amount: 2_500)
    let shares = [a, b, c]

    let unpaid = Purchase(title: "Dinner", category: "Food", accountID: account,
                          total: 10_000, date: .now, shares: shares, splitMethod: .equal)
    #expect(unpaid.personalShare == 2_500)
    #expect(unpaid.repaidTotal == 0)
    #expect(unpaid.netCost == 10_000)

    let payA = Repayment(shareID: a.id, accountID: account, amount: 2_500, date: .now)
    let afterA = Purchase(title: "Dinner", category: "Food", accountID: account,
                          total: 10_000, date: .now, shares: shares, splitMethod: .equal,
                          repayments: [payA])
    #expect(afterA.personalShare == 2_500)
    #expect(afterA.repaidTotal == 2_500)
    #expect(afterA.netCost == 7_500)

    let payBPartial = Repayment(shareID: b.id, accountID: account, amount: 1_000, date: .now)
    let afterBPartial = Purchase(title: "Dinner", category: "Food", accountID: account,
                                 total: 10_000, date: .now, shares: shares, splitMethod: .equal,
                                 repayments: [payA, payBPartial])
    #expect(afterBPartial.repaidTotal == 3_500)
    #expect(afterBPartial.netCost == 6_500)

    let payBRest = Repayment(shareID: b.id, accountID: account, amount: 1_500, date: .now)
    let payC = Repayment(shareID: c.id, accountID: account, amount: 2_500, date: .now)
    let settled = Purchase(title: "Dinner", category: "Food", accountID: account,
                           total: 10_000, date: .now, shares: shares, splitMethod: .equal,
                           repayments: [payA, payBPartial, payBRest, payC])
    #expect(settled.repaidTotal == 7_500)
    #expect(settled.netCost == 2_500)
    #expect(settled.netCost == settled.personalShare)

    let afterUndoC = Purchase(title: "Dinner", category: "Food", accountID: account,
                              total: 10_000, date: .now, shares: shares, splitMethod: .equal,
                              repayments: [payA, payBPartial, payBRest])
    #expect(afterUndoC.repaidTotal == 5_000)
    #expect(afterUndoC.netCost == 5_000)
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

@Test func settledShareClearsRemainingAndPreservesNetCost() {
    let account = UUID()
    let alice = Share(name: "Alice", amount: 2_500)
    let bob = Share(name: "Bob", amount: 2_500)
    let partial = Repayment(shareID: alice.id, accountID: account, amount: 2_000, date: .now)
    var bill = Purchase(title: "Dinner", category: "Food", accountID: account,
                        total: 10_000, date: .now, shares: [alice, bob],
                        splitMethod: .custom, repayments: [partial])

    #expect(bill.repaid(for: alice.id) == 2_000)
    #expect(bill.remaining(for: alice.id) == 500)
    #expect(bill.overpaid(for: alice.id) == 0)
    #expect(bill.outstanding == 3_000)
    #expect(bill.netCost == 8_000)

    bill.shares[0].isSettled = true
    #expect(bill.remaining(for: alice.id) == 0)
    #expect(bill.remaining(for: bob.id) == 2_500)
    #expect(bill.outstanding == 2_500)
    #expect(bill.netCost == 8_000)
    #expect(bill.shares[0].amount == 2_500)
    #expect(bill.repaid(for: alice.id) == 2_000)

    bill.shares[0].isSettled = false
    #expect(bill.remaining(for: alice.id) == 500)
    #expect(bill.outstanding == 3_000)
}

@Test func overpaymentTracksSurplusAndNeverReducesOtherFriends() {
    let account = UUID()
    let alice = Share(name: "Alice", amount: 2_500)
    let bob = Share(name: "Bob", amount: 2_500)

    let payAlice = Repayment(shareID: alice.id, accountID: account, amount: 3_500, date: .now)
    let withinBill = Purchase(title: "Dinner", category: "Food", accountID: account,
                              total: 10_000, date: .now, shares: [alice, bob],
                              repayments: [payAlice])
    #expect(withinBill.repaid(for: alice.id) == 3_500)
    #expect(withinBill.remaining(for: alice.id) == 0)
    #expect(withinBill.overpaid(for: alice.id) == 1_000)
    #expect(withinBill.remaining(for: bob.id) == 2_500)
    #expect(withinBill.overpaid(for: bob.id) == 0)
    #expect(withinBill.outstanding == 2_500)
    #expect(withinBill.netCost == 6_500)
    #expect(withinBill.repaymentSurplus == 0)

    let payBobExtra = Repayment(shareID: bob.id, accountID: account, amount: 8_000, date: .now)
    let pastBill = Purchase(title: "Dinner", category: "Food", accountID: account,
                            total: 10_000, date: .now, shares: [alice, bob],
                            repayments: [payAlice, payBobExtra])
    #expect(pastBill.repaidTotal == 11_500)
    #expect(pastBill.netCost == 0)
    #expect(pastBill.repaymentSurplus == 1_500)
    #expect(pastBill.outstanding == 0)
    #expect(pastBill.overpaid(for: bob.id) == 5_500)
    #expect(pastBill.overpaid(for: UUID()) == 0)
}

@Test func backwardsCompatibleDecodingDefaultsShareIsSettledToFalse() throws {
    let purchaseID = UUID()
    let accountID = UUID()
    let shareID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    struct LegacyShare: Encodable {
        let id: UUID
        let name: String
        let amount: Int64
    }
    struct LegacyPurchase: Encodable {
        let id: UUID
        let title: String
        let category: String
        let accountID: UUID
        let total: Int64
        let date: Date
        let shares: [LegacyShare]
        let repayments: [Repayment]
    }

    let data = try JSONEncoder().encode(LegacyPurchase(
        id: purchaseID, title: "Lunch", category: "Food", accountID: accountID,
        total: 5_000, date: date,
        shares: [LegacyShare(id: shareID, name: "Sam", amount: 2_500)],
        repayments: []
    ))
    let decoded = try JSONDecoder().decode(Purchase.self, from: data)
    #expect(decoded.shares.count == 1)
    #expect(decoded.shares[0].id == shareID)
    #expect(decoded.shares[0].name == "Sam")
    #expect(decoded.shares[0].amount == 2_500)
    #expect(decoded.shares[0].isSettled == false)

    var settled = decoded
    settled.shares[0].isSettled = true
    let reencoded = try JSONEncoder().encode(settled)
    let redecoded = try JSONDecoder().decode(Purchase.self, from: reencoded)
    #expect(redecoded.shares[0].isSettled == true)
}
