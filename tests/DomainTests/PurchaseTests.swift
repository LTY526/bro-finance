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

@Test func purchaseFXFieldsAndAccountCurrencyCodable() throws {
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

    let jpyAccount = Account(name: "Suica", kind: .wallet, openingBalance: 100_000, currencyCode: "JPY")
    let decodedJPY = try JSONDecoder().decode(Account.self, from: try JSONEncoder().encode(jpyAccount))
    #expect(decodedJPY == jpyAccount)
    #expect(decodedJPY.currencyCode == "JPY")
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

@Test func repaymentFXAndAccountSoftDeleteCodable() throws {
    let shareID = UUID()
    let accountID = UUID()
    let date = Date(timeIntervalSince1970: 1_700_002_000)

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

@Test func normalizesTagsOncePreservingFirstSpelling() {
    let long = String(repeating: "🌳", count: 32)
    let raw = ["  #Work\n", "work", "##", " # #Trip ", "TRIP", long + "a", long + "b", "", " "]
    let expected = ["Work", "Trip", long]
    #expect(Purchase.normalizeTags(raw) == expected)
    #expect(Purchase.normalizeTags(expected) == expected)
    let purchase = Purchase(title: "Lunch", category: "Food", accountID: UUID(), total: 100, date: .now, tags: raw)
    #expect(purchase.tags == expected)
}

@Test func receiptAttachmentCodableAndLegacyPurchaseDecoding() throws {
    let date = Date(timeIntervalSince1970: 1_797_310_222)
    let jpg = ReceiptAttachment(
        relativePath: "Receipts/2026/12/20261215-143022-a1b2c3d4.jpg",
        fileName: "lunch.jpg",
        mimeType: "image/jpeg",
        byteSize: 42_000,
        createdAt: date
    )
    let pdf = ReceiptAttachment(
        relativePath: "Receipts/2026/12/20261215-143023-e5f60708.pdf",
        fileName: "invoice.pdf",
        mimeType: "application/pdf",
        byteSize: 98_000,
        createdAt: date
    )

    #expect(jpg.isPDF == false)
    #expect(jpg.contentType == "image/jpeg")
    #expect(jpg.monthSectionKey() == "2026 / 12")
    #expect(pdf.isPDF == true)
    #expect(pdf.contentType == "application/pdf")

    let purchase = Purchase(
        title: "Lunch",
        category: "Food",
        accountID: UUID(),
        total: 2_500,
        date: date,
        receipts: [jpg, pdf]
    )
    let encoded = try JSONEncoder().encode(purchase)
    let decoded = try JSONDecoder().decode(Purchase.self, from: encoded)
    #expect(decoded == purchase)
    #expect(decoded.receipts == [jpg, pdf])

    // Legacy v0.1.5 JSON without a "receipts" key decodes cleanly to [].
    var rawObject = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    rawObject.removeValue(forKey: "receipts")
    let legacyData = try JSONSerialization.data(withJSONObject: rawObject)
    let legacyDecoded = try JSONDecoder().decode(Purchase.self, from: legacyData)
    #expect(legacyDecoded.receipts.isEmpty)
}

@Test func receiptAttachmentValidationRejectsTraversalAndInvalidMetadata() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let wallet = Account(name: "Wallet", kind: .wallet)
    let validDate = Date(timeIntervalSince1970: 1_797_310_222)

    let validReceipt = ReceiptAttachment(
        relativePath: "Receipts/2026/12/20261215-143022-a1b2c3d4.jpg",
        fileName: "20261215-143022-a1b2c3d4.jpg",
        mimeType: "image/jpeg",
        byteSize: 12_345,
        createdAt: validDate
    )

    // Valid on expense, income, and transfer.
    let validLedger = Ledger(
        accounts: [bank, wallet],
        purchases: [
            Purchase(kind: .expense, title: "Coffee", category: "Food", accountID: bank.id, total: 500, date: validDate, receipts: [validReceipt]),
            Purchase(kind: .income, title: "Rebate", category: "Salary", accountID: bank.id, total: 1000, date: validDate, receipts: [
                ReceiptAttachment(relativePath: "Receipts/2026/12/20261215-143023-11223344.pdf", fileName: "rebate.pdf", mimeType: "application/pdf", byteSize: 512, createdAt: validDate)
            ]),
            Purchase(kind: .transfer, title: "Move", category: "Transfer", accountID: bank.id, destinationAccountID: wallet.id, total: 2000, date: validDate, receipts: [
                ReceiptAttachment(relativePath: "Receipts/2026/12/20261215-143024-55667788.jpg", fileName: "slip.jpg", mimeType: "image/jpeg", byteSize: 2048, createdAt: validDate)
            ])
        ]
    )
    try validLedger.validate()

    // Invalid relative paths must be rejected on expense, income, and transfer alike.
    let badPaths = [
        "",
        "../secret.jpg",
        "Receipts/../secret.jpg",
        "Receipts/2026/../../etc/passwd",
        "/Receipts/2026/12/a.jpg",
        "Documents/Receipts/2026/12/a.jpg",
        "Receipts/",
        "Receipts//a.jpg",
        "Receipts/./a.jpg",
        "Receipts\\2026\\a.jpg"
    ]
    for badPath in badPaths {
        #expect(ReceiptAttachment.isValidRelativePath(badPath) == false)
        let bad = ReceiptAttachment(
            relativePath: badPath,
            fileName: "receipt.jpg",
            mimeType: "image/jpeg",
            byteSize: 100,
            createdAt: validDate
        )
        let expenseLedger = Ledger(
            accounts: [bank],
            purchases: [Purchase(title: "Bad", category: "Food", accountID: bank.id, total: 100, date: validDate, receipts: [bad])]
        )
        #expect(throws: LedgerError.self) { try expenseLedger.validate() }

        let incomeLedger = Ledger(
            accounts: [bank],
            purchases: [Purchase(kind: .income, title: "Bad", category: "Salary", accountID: bank.id, total: 100, date: validDate, receipts: [bad])]
        )
        #expect(throws: LedgerError.self) { try incomeLedger.validate() }

        let transferLedger = Ledger(
            accounts: [bank, wallet],
            purchases: [Purchase(kind: .transfer, title: "Bad", category: "Transfer", accountID: bank.id, destinationAccountID: wallet.id, total: 100, date: validDate, receipts: [bad])]
        )
        #expect(throws: LedgerError.self) { try transferLedger.validate() }
    }

    // Duplicate receipt IDs within a purchase or across purchases must be rejected.
    let duplicateSamePurchase = Ledger(
        accounts: [bank],
        purchases: [Purchase(title: "Dup", category: "Food", accountID: bank.id, total: 100, date: validDate, receipts: [validReceipt, validReceipt])]
    )
    #expect(throws: LedgerError.self) { try duplicateSamePurchase.validate() }

    let duplicateAcrossPurchases = Ledger(
        accounts: [bank],
        purchases: [
            Purchase(title: "One", category: "Food", accountID: bank.id, total: 100, date: validDate, receipts: [validReceipt]),
            Purchase(title: "Two", category: "Food", accountID: bank.id, total: 100, date: validDate, receipts: [validReceipt])
        ]
    )
    #expect(throws: LedgerError.self) { try duplicateAcrossPurchases.validate() }

    // Bad metadata (empty filename, path separator in filename, negative byteSize, empty mimeType).
    let invalidMetadata: [ReceiptAttachment] = [
        ReceiptAttachment(relativePath: "Receipts/2026/12/a.jpg", fileName: "  ", mimeType: "image/jpeg", byteSize: 10, createdAt: validDate),
        ReceiptAttachment(relativePath: "Receipts/2026/12/a.jpg", fileName: "../a.jpg", mimeType: "image/jpeg", byteSize: 10, createdAt: validDate),
        ReceiptAttachment(relativePath: "Receipts/2026/12/a.jpg", fileName: "a.jpg", mimeType: "  ", byteSize: 10, createdAt: validDate),
        ReceiptAttachment(relativePath: "Receipts/2026/12/a.jpg", fileName: "a.jpg", mimeType: "image/jpeg", byteSize: -1, createdAt: validDate)
    ]
    for bad in invalidMetadata {
        let ledger = Ledger(
            accounts: [bank],
            purchases: [Purchase(title: "Bad", category: "Food", accountID: bank.id, total: 100, date: validDate, receipts: [bad])]
        )
        #expect(throws: LedgerError.self) { try ledger.validate() }
    }
}
