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
    #expect(redecoded.originalCurrency == nil)
    #expect(redecoded.originalTotal == nil)
    #expect(redecoded.exchangeRate == nil)
    #expect(redecoded.destinationTotal == nil)
}

@Test func purchaseFXFieldsAndAccountCurrencyCodableAndBackwardsCompat() throws {
    let bankID = UUID()
    let walletID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_001_000)

    let fxExpense = Purchase(
        title: "Tokyo ramen", category: "Food", accountID: bankID, total: 4_500, date: date,
        originalCurrency: "JPY", originalTotal: 150_000, exchangeRate: 0.03
    )
    let fxTransfer = Purchase(
        kind: .transfer, title: "Top up SG", category: "Transfer",
        accountID: bankID, destinationAccountID: walletID, total: 35_400, date: date,
        exchangeRate: 3.54, destinationTotal: 10_000
    )
    let encodedPurchases = try JSONEncoder().encode([fxExpense, fxTransfer])
    let decodedPurchases = try JSONDecoder().decode([Purchase].self, from: encodedPurchases)
    #expect(decodedPurchases == [fxExpense, fxTransfer])
    #expect(decodedPurchases[0].originalCurrency == "JPY")
    #expect(decodedPurchases[0].originalTotal == 150_000)
    #expect(decodedPurchases[0].exchangeRate == 0.03)
    #expect(decodedPurchases[1].destinationTotal == 10_000)

    struct LegacyAccount: Encodable {
        let id: UUID
        let name: String
        let kind: AccountKind
        let openingBalance: Int64
    }
    let legacyAccountID = UUID()
    let legacyAccountData = try JSONEncoder().encode(
        LegacyAccount(id: legacyAccountID, name: "Checking", kind: .bank, openingBalance: 5_000)
    )
    let decodedAccount = try JSONDecoder().decode(Account.self, from: legacyAccountData)
    #expect(decodedAccount.id == legacyAccountID)
    #expect(decodedAccount.currencyCode == "USD")

    let jpyAccount = Account(name: "Suica", kind: .wallet, openingBalance: 100_000, currencyCode: "JPY")
    let decodedJPY = try JSONDecoder().decode(Account.self, from: try JSONEncoder().encode(jpyAccount))
    #expect(decodedJPY == jpyAccount)
    #expect(decodedJPY.currencyCode == "JPY")

    struct LegacyLedger: Encodable {
        let currencyCode: String
        let accounts: [LegacyAccount]
        let purchases: [Purchase]
    }
    let legacyLedgerData = try JSONEncoder().encode(
        LegacyLedger(
            currencyCode: "MYR",
            accounts: [LegacyAccount(id: legacyAccountID, name: "Maybank", kind: .bank, openingBalance: 1_000)],
            purchases: []
        )
    )
    let decodedLedger = try JSONDecoder().decode(Ledger.self, from: legacyLedgerData)
    #expect(decodedLedger.currencyCode == "MYR")
    #expect(decodedLedger.exchangeRates.isEmpty)
    #expect(decodedLedger.accounts[0].currencyCode == "USD")
}

@Test func ledgerSupportedCurrenciesRatesAndRounding() {
    #expect(Ledger.supportedCurrencies.contains("JPY"))
    #expect(Ledger.supportedCurrencies.contains("IDR"))

    let defaultSGDToMYR = Ledger.defaultRate(from: "SGD", to: "MYR")
    #expect(defaultSGDToMYR > 2.5 && defaultSGDToMYR < 4.5)
    #expect(Ledger.defaultRate(from: "MYR", to: "MYR") == 1.0)

    let ledger = Ledger(
        accounts: [
            Account(name: "MYR Bank", kind: .bank, currencyCode: "MYR"),
            Account(name: "SGD Wallet", kind: .wallet, currencyCode: "SGD")
        ],
        currencyCode: "MYR",
        exchangeRates: ["SGD": 3.505, "USD": 4.50]
    )
    #expect(ledger.rate(from: "MYR", to: "MYR") == 1.0)
    #expect(ledger.rate(from: "SGD", to: "MYR") == 3.505)
    #expect(abs(ledger.rate(from: "MYR", to: "SGD") - (1.0 / 3.505)) < 1e-12)
    #expect(abs(ledger.rate(from: "USD", to: "SGD") - (4.50 / 3.505)) < 1e-12)

    // Same currency returns untouched
    #expect(ledger.convert(12_345, from: "MYR", to: "MYR") == 12_345)
    #expect(ledger.convert(0, from: "SGD", to: "MYR") == 0)

    // Half-away-from-zero rounding on positive and negative amounts
    #expect(ledger.convert(100, from: "SGD", to: "MYR") == 351)
    #expect(ledger.convert(-100, from: "SGD", to: "MYR") == -351)
    #expect(ledger.convert(10_000, from: "USD", to: "MYR") == 45_000)

    // Decimal half-away-from-zero parity with FXConversion on binary-imprecise 1.005 rate
    let parityLedger = Ledger(
        accounts: [
            Account(name: "MYR Bank", kind: .bank, currencyCode: "MYR"),
            Account(name: "USD Bank", kind: .bank, currencyCode: "USD")
        ],
        currencyCode: "MYR",
        exchangeRates: ["USD": 1.005]
    )
    #expect(parityLedger.convert(100, from: "USD", to: "MYR") == 101)
    #expect(parityLedger.convert(-100, from: "USD", to: "MYR") == -101)
}

@Test func repaymentFXAndAccountSoftDeleteCodableBackwardsCompat() throws {
    let shareID = UUID()
    let accountID = UUID()
    let paymentID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_002_000)

    struct LegacyRepayment: Encodable {
        let id: UUID
        let shareID: UUID
        let accountID: UUID
        let amount: Int64
        let date: Date
    }
    let legacyRepaymentData = try JSONEncoder().encode(
        LegacyRepayment(id: paymentID, shareID: shareID, accountID: accountID, amount: 2_500, date: date)
    )
    let decodedLegacy = try JSONDecoder().decode(Repayment.self, from: legacyRepaymentData)
    #expect(decodedLegacy.id == paymentID)
    #expect(decodedLegacy.amount == 2_500)
    #expect(decodedLegacy.creditedAmount == nil)
    #expect(decodedLegacy.exchangeRate == nil)

    let fxRepayment = Repayment(
        shareID: shareID, accountID: accountID, amount: 2_500, date: date,
        creditedAmount: 8_750, exchangeRate: 3.50
    )
    let decodedFX = try JSONDecoder().decode(Repayment.self, from: try JSONEncoder().encode(fxRepayment))
    #expect(decodedFX == fxRepayment)
    #expect(decodedFX.creditedAmount == 8_750)
    #expect(decodedFX.exchangeRate == 3.50)

    let deletedAccount = Account(name: "Old Bank", kind: .bank, currencyCode: "MYR", isDeleted: true)
    let decodedAccount = try JSONDecoder().decode(Account.self, from: try JSONEncoder().encode(deletedAccount))
    #expect(decodedAccount == deletedAccount)
    #expect(decodedAccount.isDeleted == true)
}
