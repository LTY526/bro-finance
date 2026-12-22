import Application
import Domain
import Foundation
import Testing

private final class MemoryStore: PurchaseStore {
    enum Failure: Error { case save }
    var data = Ledger()
    var fail = false

    func load() -> Ledger { data }
    func save(_ ledger: Ledger) throws {
        if fail { throw Failure.save }
        data = ledger
    }
}

private struct Fixture {
    let store = MemoryStore()
    let card = Account(name: "Card", kind: .creditCard, openingBalance: -1000)
    let friend = Share(name: "A", amount: 700)
    let session: LedgerSession
    let bill: Purchase

    init() throws {
        session = try LedgerSession(store: store)
        let draft = Purchase(title: "Meal", category: "Food", accountID: card.id,
                             total: 1000, date: .now, shares: [friend])
        try session.saveAccount(card)
        try session.savePurchase(draft)
        bill = session.ledger.purchases[0]
    }

    func payment(_ amount: Int64) -> Repayment {
        Repayment(shareID: friend.id, accountID: card.id, amount: amount, date: .now)
    }
}

@Test func failedSaveAndRetry() throws {
    let f = try Fixture()
    let payment = f.payment(200)
    let original = f.session.ledger
    f.store.fail = true
    #expect(throws: MemoryStore.Failure.save) { try f.session.record(payment, for: f.bill.id) }
    #expect(f.session.ledger == original)
    #expect(f.store.data == original)
    f.store.fail = false
    try f.session.record(payment, for: f.bill.id)
    try f.session.record(payment, for: f.bill.id)
    #expect(f.session.ledger.balance(for: f.card.id) == -1800)
    #expect(f.session.ledger.outstanding == 500)
    let conflict = Repayment(id: payment.id, shareID: f.friend.id, accountID: f.card.id,
                             amount: 100, date: payment.date)
    #expect(throws: LedgerError.self) { try f.session.record(conflict, for: f.bill.id) }
    #expect(f.store.data.outstanding == 500)
}

@Test func paidEditsAndStaleDrafts() throws {
    let f = try Fixture()
    let session = f.session
    let payment = f.payment(100)
    try session.record(payment, for: f.bill.id)
    #expect(throws: LedgerError.self) { try session.savePurchase(f.bill) }
    #expect(throws: LedgerError.self) { try session.deletePurchase(id: f.bill.id) }
    var draft = session.ledger.purchases[0]
    draft.title = "Dinner"
    draft.category = "Restaurant"
    try session.savePurchase(draft)
    #expect(session.ledger.purchases[0].repayments == [payment])
    #expect(session.ledger.purchases[0].title == "Dinner")
    let paid = session.ledger.purchases[0]
    var edited = paid
    edited.shares = []
    #expect(throws: LedgerError.linkedPayments(friends: ["A"])) { try session.savePurchase(edited) }
    edited = paid
    edited.total = 1200
    #expect(throws: LedgerError.linkedPayments(friends: ["A"])) { try session.savePurchase(edited) }
    try session.undo(repaymentID: payment.id, for: f.bill.id)
    #expect(throws: LedgerError.self) { try session.savePurchase(paid) }
    var unpaid = session.ledger.purchases[0]
    unpaid.shares = []
    try session.savePurchase(unpaid)
    #expect(session.ledger.outstanding == 0)
    #expect(session.ledger.purchases.count == 1)
    #expect(session.ledger.balance(for: f.card.id) == -2000)
    try session.deletePurchase(id: f.bill.id)
    #expect(throws: LedgerError.self) { try session.savePurchase(f.bill) }
    #expect(session.ledger.balance(for: f.card.id) == -1000)
}

@Test func invalidPaymentsNeverChangeBalances() throws {
    let f = try Fixture()
    try f.session.record(f.payment(300), for: f.bill.id)
    let before = f.session.ledger
    for payment in [
        f.payment(1_000_000_000_001), f.payment(0), f.payment(-1), f.payment(.max),
        Repayment(shareID: UUID(), accountID: f.card.id, amount: 10, date: .now),
        Repayment(shareID: f.friend.id, accountID: UUID(), amount: 10, date: .now)
    ] {
        #expect(throws: LedgerError.self) { try f.session.record(payment, for: f.bill.id) }
    }
    #expect(throws: LedgerError.self) { try f.session.record(f.payment(100), for: UUID()) }
    #expect(throws: LedgerError.self) { try f.session.undo(repaymentID: UUID(), for: f.bill.id) }
    #expect(f.session.ledger == before)
    #expect(f.store.data == before)
}

@Test func invalidDraftsAndLoads() throws {
    let f = try Fixture()
    let before = f.session.ledger
    for shares in [
        [f.friend, f.friend], [f.friend, Share(name: " a ", amount: 10)],
        [Share(name: " ", amount: 1)], [Share(name: "B", amount: 0)],
        [Share(name: "B", amount: 1001)], [Share(name: "B", amount: .min)],
        [Share(name: "A", amount: .max), Share(name: "B", amount: .max)]
    ] {
        var draft = f.bill
        draft.shares = shares
        #expect(throws: LedgerError.self) { try f.session.savePurchase(draft) }
    }
    var draft = f.bill
    draft.splitMethod = .equal
    #expect(throws: LedgerError.self) { try f.session.savePurchase(draft) }
    draft = f.bill
    draft.title = " "
    #expect(throws: LedgerError.self) { try f.session.savePurchase(draft) }
    draft = f.bill
    draft.category = "\n"
    #expect(throws: LedgerError.self) { try f.session.savePurchase(draft) }
    draft = f.bill
    draft.accountID = UUID()
    #expect(throws: LedgerError.self) { try f.session.savePurchase(draft) }
    #expect(f.session.ledger == before)
    f.store.data = Ledger(accounts: [f.card, f.card])
    #expect(throws: LedgerError.self) { try LedgerSession(store: f.store) }
}

@Test func competingEditsCannotOverwriteNewerValues() throws {
    let f = try Fixture()
    var first = f.bill
    var second = f.bill
    first.total = 1500
    second.title = "Old draft"
    try f.session.savePurchase(first)
    #expect(throws: LedgerError.self) { try f.session.savePurchase(second) }
    #expect(f.session.ledger.purchases[0].total == 1500)
    var card = f.card
    card.name = "Travel card"
    try f.session.saveAccount(card)
    #expect(throws: LedgerError.self) { try f.session.saveAccount(f.card) }
    #expect(f.session.ledger.accounts[0].name == "Travel card")
}

@Test func paymentIDsAreUniqueAcrossBills() throws {
    let f = try Fixture()
    let first = f.payment(100)
    try f.session.record(first, for: f.bill.id)
    let friend = Share(name: "A", amount: 200)
    let next = Purchase(title: "Lunch", category: "Food", accountID: f.card.id,
                        total: 400, date: .now, shares: [friend])
    try f.session.savePurchase(next)
    let duplicate = Repayment(id: first.id, shareID: friend.id, accountID: f.card.id,
                              amount: 100, date: first.date)
    #expect(throws: LedgerError.self) { try f.session.record(duplicate, for: next.id) }
    #expect(throws: LedgerError.self) { try f.session.undo(repaymentID: first.id, for: next.id) }
    #expect(f.session.ledger.outstanding == 800)
    #expect(f.session.ledger.balance(for: f.card.id) == -2300)
}

@Test func partialPaymentsAffectOnlyTheOpenListAndDestination() throws {
    let f = try Fixture()
    let session = f.session
    let bank = Account(name: "Bank", kind: .bank)
    try session.saveAccount(bank)
    let first = Repayment(shareID: f.friend.id, accountID: bank.id, amount: 325, date: .now)
    try session.record(first, for: f.bill.id)
    let open = try #require(session.ledger.outstandingShares.first)
    #expect(open.id == f.friend.id)
    #expect(open.purchaseID == f.bill.id)
    #expect(open.date == f.bill.date)
    #expect(open.remaining == 375)
    #expect(session.ledger.balance(for: bank.id) == 325)
    #expect(session.ledger.balance(for: f.card.id) == -2_000)
    try session.record(f.payment(375), for: f.bill.id)
    #expect(session.ledger.outstandingShares.isEmpty)
    try session.undo(repaymentID: first.id, for: f.bill.id)
    #expect(session.ledger.outstandingShares.first?.remaining == 325)
    #expect(session.ledger.balance(for: bank.id) == 0)
    #expect(throws: LedgerError.duplicatePayment) { try session.record(first, for: f.bill.id) }
}

@Test func groupingUsesTheSelectedCalendarAtTheMonthBoundary() throws {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = .gmt
    var malaysia = utc
    malaysia.timeZone = try #require(TimeZone(identifier: "Asia/Kuala_Lumpur"))
    let instant = try #require(utc.date(from: DateComponents(year: 2026, month: 1, day: 31, hour: 20)))
    let january = instant.addingTimeInterval(-86_400)
    let february = instant.addingTimeInterval(86_400)
    let bank = Account(name: "Bank", kind: .bank)
    let bill = Purchase(title: "Dinner", category: "Food", accountID: bank.id,
                        total: 10_000, date: instant, shares: [Share(name: "Group", amount: 7_500)])
    let ledger = Ledger(accounts: [bank], purchases: [bill])
    #expect(ledger.spent(in: january, calendar: utc) == 10_000)
    #expect(ledger.spent(in: january, calendar: malaysia) == 0)
    let month = ledger.summary(in: february, calendar: malaysia)
    #expect(month.spent == 10_000)
    #expect(month.paid == 10_000)
    #expect(month.balance == -10_000)
    #expect(month.purchases == [bill])
}

@Test func accountNamesAreUnambiguousAndBaseCurrencyIsUnlocked() throws {
    let session = try LedgerSession(store: MemoryStore())
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 200, currencyCode: "USD")
    try session.saveAccount(bank)
    #expect(throws: LedgerError.self) { try session.saveAccount(Account(name: "  bank  ", kind: .wallet)) }
    #expect(session.ledger.canChangeCurrency == true)
    try session.changeCurrency("MYR")
    #expect(session.ledger.currencyCode == "MYR")
    #expect(session.ledger.accounts.count == 1)
    #expect(session.ledger.accounts[0].currencyCode == "USD")
}

@Test func incomeTransferAndExpenseBalancesAndMonthlySummary() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let jan10 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 10, hour: 12)))
    let jan15 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))
    let jan20 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 20, hour: 12)))
    let jan25 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 25, hour: 12)))
    let feb02 = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 2, hour: 12)))

    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let card = Account(name: "Card", kind: .creditCard)
    let wallet = Account(name: "Wallet", kind: .wallet)
    let session = try LedgerSession(store: MemoryStore())
    for account in [bank, card, wallet] { try session.saveAccount(account) }

    let salary = Purchase(kind: .income, title: "Salary", category: "Salary",
                          accountID: bank.id, total: 500_000, date: jan10)
    let friend = Share(name: "Sam", amount: 6_000)
    let dinner = Purchase(kind: .expense, title: "Dinner", category: "Food/Dinner",
                          accountID: card.id, total: 10_000, date: jan15, shares: [friend])
    let bus = Purchase(kind: .expense, title: "Commute", category: "Transportation/Bus",
                       accountID: wallet.id, total: 450, date: jan20)
    let payoff = Purchase(kind: .transfer, title: "Pay card", category: "Transfer",
                          accountID: bank.id, destinationAccountID: card.id, total: 10_000, date: jan25)

    for tx in [salary, dinner, bus, payoff] {
        try session.savePurchase(tx)
    }

    let janBeforeRepayments = session.ledger.summary(in: jan10, calendar: calendar)
    #expect(janBeforeRepayments.paid == 10_450)
    #expect(janBeforeRepayments.spent == 10_450)
    #expect(janBeforeRepayments.income == 500_000)
    #expect(janBeforeRepayments.balance == 489_550)

    // Repayments (in Jan and Feb) reduce spending in the purchase's month and never count as income
    try session.record(Repayment(shareID: friend.id, accountID: bank.id, amount: 2_000, date: jan25), for: dinner.id)
    let janAfterPartial = session.ledger.summary(in: jan10, calendar: calendar)
    #expect(janAfterPartial.spent == 8_450)
    #expect(janAfterPartial.balance == 491_550)

    try session.record(Repayment(shareID: friend.id, accountID: wallet.id, amount: 4_000, date: feb02), for: dinner.id)

    #expect(session.ledger.balance(for: bank.id) == 592_000)   // 100_000 + 500_000 - 10_000 + 2_000
    #expect(session.ledger.balance(for: card.id) == 0)         // -10_000 + 10_000
    #expect(session.ledger.balance(for: wallet.id) == 3_550)   // -450 + 4_000

    let jan = session.ledger.summary(in: jan10, calendar: calendar)
    #expect(jan.paid == 10_450)
    #expect(jan.spent == 4_450)
    #expect(jan.income == 500_000)
    #expect(jan.balance == 495_550)
    #expect(jan.purchases.count == 4)
    #expect(jan.purchases.map(\.id) == [payoff.id, bus.id, dinner.id, salary.id])

    let feb = session.ledger.summary(in: feb02, calendar: calendar)
    #expect(feb.paid == 0)
    #expect(feb.spent == 0)
    #expect(feb.income == 0)
    #expect(feb.balance == 0)
    #expect(feb.purchases.isEmpty)
}

@Test func monthlyNetCostTracksRepaymentsUndoAndCrossMonthSettlement() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let jan15 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))
    let feb05 = try #require(calendar.date(from: DateComponents(year: 2026, month: 2, day: 5, hour: 12)))

    let card = Account(name: "Card", kind: .creditCard)
    let bank = Account(name: "Bank", kind: .bank)
    let session = try LedgerSession(store: MemoryStore())
    try session.saveAccount(card)
    try session.saveAccount(bank)

    let a = Share(name: "A", amount: 2_500)
    let b = Share(name: "B", amount: 2_500)
    let c = Share(name: "C", amount: 2_500)
    let dinner = Purchase(title: "Dinner", category: "Food", accountID: card.id,
                          total: 10_000, date: jan15, shares: [a, b, c], splitMethod: .equal)
    try session.savePurchase(dinner)

    #expect(session.ledger.summary(in: jan15, calendar: calendar).spent == 10_000)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).balance == -10_000)

    let payA = Repayment(shareID: a.id, accountID: bank.id, amount: 2_500, date: jan15)
    try session.record(payA, for: dinner.id)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).spent == 7_500)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).balance == -7_500)

    let payBPartial = Repayment(shareID: b.id, accountID: bank.id, amount: 1_000, date: jan15)
    try session.record(payBPartial, for: dinner.id)
    #expect(session.ledger.summary(in: jan15, calendar: calendar).spent == 6_500)

    let payBRest = Repayment(shareID: b.id, accountID: bank.id, amount: 1_500, date: feb05)
    let payC = Repayment(shareID: c.id, accountID: bank.id, amount: 2_500, date: feb05)
    try session.record(payBRest, for: dinner.id)
    try session.record(payC, for: dinner.id)

    let janSettled = session.ledger.summary(in: jan15, calendar: calendar)
    #expect(janSettled.spent == 2_500)
    #expect(janSettled.balance == -2_500)
    #expect(janSettled.purchases[0].netCost == 2_500)
    #expect(janSettled.purchases[0].personalShare == 2_500)

    let feb = session.ledger.summary(in: feb05, calendar: calendar)
    #expect(feb.spent == 0)
    #expect(feb.income == 0)
    #expect(feb.balance == 0)

    try session.undo(repaymentID: payC.id, for: dinner.id)
    let janAfterUndo = session.ledger.summary(in: jan15, calendar: calendar)
    #expect(janAfterUndo.spent == 5_000)
    #expect(janAfterUndo.balance == -5_000)
    #expect(janAfterUndo.purchases[0].netCost == 5_000)
}

@Test func repaidExpenseCannotChangeKindOrDestination() throws {
    let f = try Fixture()
    let bank = Account(name: "Bank", kind: .bank)
    try f.session.saveAccount(bank)
    try f.session.record(f.payment(200), for: f.bill.id)

    let paid = f.session.ledger.purchases[0]
    var asIncome = paid
    asIncome.kind = .income
    #expect(throws: LedgerError.linkedPayments(friends: ["A"])) {
        try f.session.savePurchase(asIncome)
    }

    var withDest = paid
    withDest.destinationAccountID = bank.id
    #expect(throws: LedgerError.linkedPayments(friends: ["A"])) {
        try f.session.savePurchase(withDest)
    }

    // Cannot record repayments on income or transfer
    let income = Purchase(kind: .income, title: "Bonus", category: "Bonus",
                          accountID: bank.id, total: 5_000, date: .now)
    let transfer = Purchase(kind: .transfer, title: "Move", category: "Transfer",
                            accountID: bank.id, destinationAccountID: f.card.id, total: 5_000, date: .now)
    try f.session.savePurchase(income)
    try f.session.savePurchase(transfer)
    #expect(throws: LedgerError.self) {
        try f.session.record(Repayment(shareID: UUID(), accountID: bank.id, amount: 100, date: .now), for: income.id)
    }
    #expect(throws: LedgerError.self) {
        try f.session.record(Repayment(shareID: UUID(), accountID: bank.id, amount: 100, date: .now), for: transfer.id)
    }
}

@Test func incomeAndTransferValidationRules() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let savings = Account(name: "Savings", kind: .wallet)
    let friend = Share(name: "Alex", amount: 500)
    let repayment = Repayment(shareID: friend.id, accountID: bank.id, amount: 500, date: .now)

    let validStore = MemoryStore()
    let session = try LedgerSession(store: validStore)
    try session.saveAccount(bank)
    try session.saveAccount(savings)
    try session.savePurchase(Purchase(kind: .expense, title: "Bus", category: "Transportation/Bus",
                                      accountID: bank.id, total: 250, date: .now))
    try session.savePurchase(Purchase(kind: .income, title: "Salary", category: "Salary",
                                      accountID: bank.id, total: 300_000, date: .now))
    try session.savePurchase(Purchase(kind: .transfer, title: "To savings", category: "Transfer",
                                      accountID: bank.id, destinationAccountID: savings.id,
                                      total: 50_000, date: .now))
    let before = session.ledger

    let invalidPurchases: [Purchase] = [
        // Expense cannot have destination account
        Purchase(kind: .expense, title: "Bad expense", category: "Food",
                 accountID: bank.id, destinationAccountID: savings.id, total: 1000, date: .now),
        // Income cannot have destination account, shares, splitMethod, or repayments
        Purchase(kind: .income, title: "Bad income dest", category: "Salary",
                 accountID: bank.id, destinationAccountID: savings.id, total: 1000, date: .now),
        Purchase(kind: .income, title: "Bad income shares", category: "Salary",
                 accountID: bank.id, total: 1000, date: .now, shares: [friend]),
        Purchase(kind: .income, title: "Bad income split", category: "Salary",
                 accountID: bank.id, total: 1000, date: .now, splitMethod: .equal),
        Purchase(kind: .income, title: "Bad income repayment", category: "Salary",
                 accountID: bank.id, total: 1000, date: .now, repayments: [repayment]),
        // Transfer requires distinct existing destination and no shares/repayments/splitMethod
        Purchase(kind: .transfer, title: "Missing dest", category: "Transfer",
                 accountID: bank.id, destinationAccountID: nil, total: 1000, date: .now),
        Purchase(kind: .transfer, title: "Unknown dest", category: "Transfer",
                 accountID: bank.id, destinationAccountID: UUID(), total: 1000, date: .now),
        Purchase(kind: .transfer, title: "Same account", category: "Transfer",
                 accountID: bank.id, destinationAccountID: bank.id, total: 1000, date: .now),
        Purchase(kind: .transfer, title: "Transfer split shares", category: "Transfer",
                 accountID: bank.id, destinationAccountID: savings.id, total: 1000, date: .now, shares: [friend]),
        Purchase(kind: .transfer, title: "Transfer split method", category: "Transfer",
                 accountID: bank.id, destinationAccountID: savings.id, total: 1000, date: .now, splitMethod: .custom),
        Purchase(kind: .transfer, title: "Transfer repayment", category: "Transfer",
                 accountID: bank.id, destinationAccountID: savings.id, total: 1000, date: .now, repayments: [repayment])
    ]

    for invalid in invalidPurchases {
        #expect(throws: LedgerError.self) { try session.savePurchase(invalid) }
        let store = MemoryStore()
        store.data = Ledger(accounts: [bank, savings], purchases: [invalid])
        #expect(throws: LedgerError.self) { try LedgerSession(store: store) }
    }
    #expect(session.ledger == before)
}

@Test func settleAndReopenPartialShare() throws {
    let f = try Fixture()
    let session = f.session
    let partial = f.payment(500)
    try session.record(partial, for: f.bill.id)
    #expect(session.ledger.outstanding == 200)
    #expect(session.ledger.purchases[0].netCost == 500)

    try session.setSettled(true, shareID: f.friend.id, for: f.bill.id)
    let settledBill = session.ledger.purchases[0]
    #expect(settledBill.shares[0].isSettled == true)
    #expect(settledBill.shares[0].amount == 700)
    #expect(settledBill.remaining(for: f.friend.id) == 0)
    #expect(settledBill.outstanding == 0)
    #expect(settledBill.netCost == 500)
    #expect(session.ledger.outstanding == 0)
    #expect(session.ledger.outstandingShares.isEmpty)

    try session.setSettled(false, shareID: f.friend.id, for: f.bill.id)
    let reopenedBill = session.ledger.purchases[0]
    #expect(reopenedBill.shares[0].isSettled == false)
    #expect(reopenedBill.remaining(for: f.friend.id) == 200)
    #expect(reopenedBill.outstanding == 200)
    #expect(session.ledger.outstandingShares.count == 1)

    // Invalid IDs fail cleanly without altering state
    #expect(throws: LedgerError.unknownPurchase) {
        try session.setSettled(true, shareID: f.friend.id, for: UUID())
    }
    #expect(throws: LedgerError.self) {
        try session.setSettled(true, shareID: UUID(), for: f.bill.id)
    }

    // Undoing a repayment on a settled share clears isSettled
    try session.setSettled(true, shareID: f.friend.id, for: f.bill.id)
    #expect(session.ledger.purchases[0].shares[0].isSettled == true)
    try session.undo(repaymentID: partial.id, for: f.bill.id)
    #expect(session.ledger.purchases[0].shares[0].isSettled == false)
    #expect(session.ledger.purchases[0].remaining(for: f.friend.id) == 700)
    #expect(session.ledger.outstanding == 700)
}

@Test func atomicRecordWithSettleShare() throws {
    let f = try Fixture()
    let session = f.session
    let partial = f.payment(500)
    try session.record(partial, for: f.bill.id, settleShare: true)

    let bill = session.ledger.purchases[0]
    #expect(bill.repayments == [partial])
    #expect(bill.shares[0].isSettled == true)
    #expect(bill.remaining(for: f.friend.id) == 0)
    #expect(bill.outstanding == 0)
    #expect(bill.netCost == 500)
    #expect(session.ledger.outstandingShares.isEmpty)

    // Idempotent retry succeeds without duplicating payment
    try session.record(partial, for: f.bill.id, settleShare: true)
    #expect(session.ledger.purchases[0].repayments.count == 1)

    // Undo clears isSettled so full share reopens
    try session.undo(repaymentID: partial.id, for: f.bill.id)
    #expect(session.ledger.purchases[0].shares[0].isSettled == false)
    #expect(session.ledger.purchases[0].remaining(for: f.friend.id) == 700)
}

@Test func overpaymentWithinBillTotalReducesNetCostWithoutIncome() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let jan15 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))

    let card = Account(name: "Card", kind: .creditCard)
    let bank = Account(name: "Bank", kind: .bank)
    let session = try LedgerSession(store: MemoryStore())
    try session.saveAccount(card)
    try session.saveAccount(bank)

    let alice = Share(name: "Alice", amount: 2_500)
    let bob = Share(name: "Bob", amount: 2_500)
    let bill = Purchase(title: "Dinner", category: "Food", accountID: card.id,
                        total: 10_000, date: jan15, shares: [alice, bob], splitMethod: .custom)
    try session.savePurchase(bill)

    let overpay = Repayment(shareID: alice.id, accountID: bank.id, amount: 3_500, date: jan15)
    try session.record(overpay, for: bill.id)

    let updated = session.ledger.purchases[0]
    #expect(session.ledger.balance(for: bank.id) == 3_500)
    #expect(session.ledger.balance(for: card.id) == -10_000)
    #expect(updated.overpaid(for: alice.id) == 1_000)
    #expect(updated.remaining(for: alice.id) == 0)
    #expect(updated.remaining(for: bob.id) == 2_500)
    #expect(updated.outstanding == 2_500)
    #expect(updated.netCost == 6_500)
    #expect(updated.repaymentSurplus == 0)

    let summary = session.ledger.summary(in: jan15, calendar: calendar)
    #expect(summary.spent == 6_500)
    #expect(summary.income == 0)
    #expect(summary.balance == -6_500)
}

@Test func overpaymentPastBillTotalFlowsSurplusIntoMonthlyIncome() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let jan15 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))

    let card = Account(name: "Card", kind: .creditCard)
    let bank = Account(name: "Bank", kind: .bank)
    let session = try LedgerSession(store: MemoryStore())
    try session.saveAccount(card)
    try session.saveAccount(bank)

    let alice = Share(name: "Alice", amount: 5_000)
    let bill = Purchase(title: "Dinner", category: "Food", accountID: card.id,
                        total: 10_000, date: jan15, shares: [alice], splitMethod: .equal)
    try session.savePurchase(bill)

    let bigOverpay = Repayment(shareID: alice.id, accountID: bank.id, amount: 12_000, date: jan15)
    try session.record(bigOverpay, for: bill.id)

    let updated = session.ledger.purchases[0]
    #expect(updated.netCost == 0)
    #expect(updated.repaymentSurplus == 2_000)
    #expect(updated.overpaid(for: alice.id) == 7_000)
    #expect(updated.remaining(for: alice.id) == 0)
    #expect(session.ledger.balance(for: bank.id) == 12_000)
    #expect(session.ledger.balance(for: card.id) == -10_000)

    let summary = session.ledger.summary(in: jan15, calendar: calendar)
    #expect(summary.paid == 10_000)
    #expect(summary.spent == 0)
    #expect(summary.income == 2_000)
    #expect(summary.balance == 2_000)
}

@Test func repaidExpenseAllowsSplitEditsKeepingRepaidFriends() throws {
    let card = Account(name: "Card", kind: .creditCard)
    let bank = Account(name: "Bank", kind: .bank)
    let session = try LedgerSession(store: MemoryStore())
    try session.saveAccount(card)
    try session.saveAccount(bank)

    let alice = Share(name: "Alice", amount: 3_000)
    let bob = Share(name: "Bob", amount: 3_000)
    let bill = Purchase(title: "Dinner", category: "Food", accountID: card.id,
                        total: 10_000, date: .now, shares: [alice, bob], splitMethod: .custom)
    try session.savePurchase(bill)

    let alicePayment = Repayment(shareID: alice.id, accountID: bank.id, amount: 2_000, date: .now)
    try session.record(alicePayment, for: bill.id)

    // Adjusting Alice's share, removing unpaid Bob, adding Charlie, and switching splitMethod succeeds
    var adjusted = session.ledger.purchases[0]
    adjusted.shares = [
        Share(id: alice.id, name: "Alice", amount: 4_000),
        Share(name: "Charlie", amount: 2_000)
    ]
    adjusted.splitMethod = .custom
    try session.savePurchase(adjusted)
    #expect(session.ledger.purchases[0].shares.map(\.name) == ["Alice", "Charlie"])
    #expect(session.ledger.purchases[0].remaining(for: alice.id) == 2_000)
    #expect(session.ledger.purchases[0].outstanding == 4_000)

    // Switching to equal split while keeping repaid Alice succeeds
    var equalAdjusted = session.ledger.purchases[0]
    equalAdjusted.shares = [Share(id: alice.id, name: "Alice", amount: 5_000)]
    equalAdjusted.splitMethod = .equal
    try session.savePurchase(equalAdjusted)
    #expect(session.ledger.purchases[0].splitMethod == .equal)
    #expect(session.ledger.purchases[0].remaining(for: alice.id) == 3_000)

    // Removing repaid Alice still throws paymentBlock
    var removingAlice = session.ledger.purchases[0]
    removingAlice.shares = [Share(name: "Charlie", amount: 5_000)]
    #expect(throws: LedgerError.linkedPayments(friends: ["Alice"])) {
        try session.savePurchase(removingAlice)
    }

    // Core locked fields (total, accountID, date, kind, destinationAccountID) remain locked
    let current = session.ledger.purchases[0]
    var changedAccount = current
    changedAccount.accountID = bank.id
    #expect(throws: LedgerError.linkedPayments(friends: ["Alice"])) {
        try session.savePurchase(changedAccount)
    }
    var changedDate = current
    changedDate.date = current.date.addingTimeInterval(3600)
    #expect(throws: LedgerError.linkedPayments(friends: ["Alice"])) {
        try session.savePurchase(changedDate)
    }
}

@Test func multiCurrencyCustomRatesRebasingAndPerAccountCurrencyLock() throws {
    let store = MemoryStore()
    let myrBank = Account(name: "Maybank", kind: .bank, openingBalance: 100_000, currencyCode: "MYR")
    let sgdWallet = Account(name: "Wise SGD", kind: .wallet, openingBalance: 50_000, currencyCode: "SGD")
    let session = try LedgerSession(
        store: store,
        initial: Ledger(accounts: [myrBank, sgdWallet], currencyCode: "MYR")
    )

    // Custom exchange rates and validation
    try session.setExchangeRate(3.50, for: "SGD")
    try session.setExchangeRate(4.50, for: "USD")
    #expect(session.ledger.rate(from: "SGD", to: "MYR") == 3.50)
    #expect(session.ledger.rate(from: "USD", to: "MYR") == 4.50)

    #expect(throws: LedgerError.self) { try session.setExchangeRate(3.0, for: "ZZZ") }
    #expect(throws: LedgerError.self) { try session.setExchangeRate(0, for: "SGD") }
    #expect(throws: LedgerError.self) { try session.setExchangeRate(-1.5, for: "SGD") }
    #expect(throws: LedgerError.self) { try session.setExchangeRate(.nan, for: "SGD") }
    #expect(throws: LedgerError.self) { try session.setExchangeRate(.infinity, for: "SGD") }
    #expect(throws: LedgerError.self) { try session.setExchangeRate(1.5, for: "MYR") }
    try session.setExchangeRate(1.0, for: "MYR")
    #expect(session.ledger.exchangeRates["MYR"] == nil)

    // Changing base currency MYR -> SGD keeps account currencies intact and rebases custom rates
    try session.changeCurrency("SGD")
    #expect(session.ledger.currencyCode == "SGD")
    #expect(session.ledger.currency(for: myrBank.id) == "MYR")
    #expect(session.ledger.currency(for: sgdWallet.id) == "SGD")
    #expect(abs(session.ledger.rate(from: "MYR", to: "SGD") - (1.0 / 3.50)) < 1e-12)
    #expect(abs(session.ledger.rate(from: "USD", to: "SGD") - (4.50 / 3.50)) < 1e-12)
    #expect(abs(session.ledger.rate(from: "SGD", to: "MYR") - 3.50) < 1e-12)

    // Switching back SGD -> MYR restores exact custom rates
    try session.changeCurrency("MYR")
    #expect(abs(session.ledger.rate(from: "SGD", to: "MYR") - 3.50) < 1e-12)
    #expect(abs(session.ledger.rate(from: "USD", to: "MYR") - 4.50) < 1e-12)

    // Resetting custom rate falls back to default rate
    try session.resetExchangeRate(for: "USD")
    #expect(session.ledger.exchangeRates["USD"] == nil)
    #expect(session.ledger.rate(from: "USD", to: "MYR") == Ledger.defaultRate(from: "USD", to: "MYR"))

    // Account without activity can change currency; account with activity cannot
    var editableWallet = session.ledger.accounts[1]
    editableWallet.currencyCode = "JPY"
    try session.saveAccount(editableWallet)
    #expect(session.ledger.currency(for: sgdWallet.id) == "JPY")

    var backToSGD = session.ledger.accounts[1]
    backToSGD.currencyCode = "SGD"
    try session.saveAccount(backToSGD)

    try session.savePurchase(Purchase(
        title: "MRT", category: "Transportation", accountID: sgdWallet.id, total: 250, date: .now
    ))
    #expect(session.ledger.hasActivity(for: sgdWallet.id) == true)
    #expect(session.ledger.hasActivity(for: myrBank.id) == false)

    var lockedWallet = session.ledger.accounts[1]
    lockedWallet.currencyCode = "USD"
    #expect(throws: LedgerError.self) { try session.saveAccount(lockedWallet) }
    #expect(session.ledger.currency(for: sgdWallet.id) == "SGD")
}

@Test func crossCurrencyTransferAndFXValidation() throws {
    let myrBank = Account(name: "MYR Bank", kind: .bank, openingBalance: 100_000, currencyCode: "MYR")
    let sgdWallet = Account(name: "SGD Wallet", kind: .wallet, openingBalance: 5_000, currencyCode: "SGD")
    let session = try LedgerSession(
        store: MemoryStore(),
        initial: Ledger(accounts: [myrBank, sgdWallet], currencyCode: "MYR")
    )

    let transfer = Purchase(
        kind: .transfer, title: "Convert to SGD", category: "Transfer",
        accountID: myrBank.id, destinationAccountID: sgdWallet.id,
        total: 35_400, date: .now, exchangeRate: 3.54, destinationTotal: 10_000
    )
    try session.savePurchase(transfer)
    #expect(session.ledger.balance(for: myrBank.id) == 64_600)
    #expect(session.ledger.balance(for: sgdWallet.id) == 15_000)

    let foreignExpense = Purchase(
        kind: .expense, title: "Hotel", category: "Travel", accountID: myrBank.id,
        total: 30_000, date: .now, originalCurrency: "SGD", originalTotal: 10_000, exchangeRate: 3.0
    )
    try session.savePurchase(foreignExpense)
    #expect(session.ledger.balance(for: myrBank.id) == 34_600)

    let invalidFX: [Purchase] = [
        // Unsupported originalCurrency
        Purchase(title: "Bad cur", category: "Food", accountID: myrBank.id, total: 1_000, date: .now,
                 originalCurrency: "ZZZ", originalTotal: 500),
        // Missing originalTotal when originalCurrency is set
        Purchase(title: "Missing orig", category: "Food", accountID: myrBank.id, total: 1_000, date: .now,
                 originalCurrency: "SGD", originalTotal: nil),
        // Non-positive originalTotal
        Purchase(title: "Zero orig", category: "Food", accountID: myrBank.id, total: 1_000, date: .now,
                 originalCurrency: "SGD", originalTotal: 0),
        // originalTotal without originalCurrency
        Purchase(title: "Orphan orig", category: "Food", accountID: myrBank.id, total: 1_000, date: .now,
                 originalCurrency: nil, originalTotal: 500),
        // Invalid exchangeRate
        Purchase(title: "Zero rate", category: "Food", accountID: myrBank.id, total: 1_000, date: .now,
                 originalCurrency: "SGD", originalTotal: 500, exchangeRate: 0),
        Purchase(title: "NaN rate", category: "Food", accountID: myrBank.id, total: 1_000, date: .now,
                 originalCurrency: "SGD", originalTotal: 500, exchangeRate: .nan),
        // destinationTotal on expense
        Purchase(kind: .expense, title: "Dest on exp", category: "Food", accountID: myrBank.id,
                 total: 1_000, date: .now, destinationTotal: 500),
        // Non-positive destinationTotal on transfer
        Purchase(kind: .transfer, title: "Zero dest", category: "Transfer",
                 accountID: myrBank.id, destinationAccountID: sgdWallet.id,
                 total: 1_000, date: .now, destinationTotal: 0)
    ]
    for bad in invalidFX {
        #expect(throws: LedgerError.self) { try session.savePurchase(bad) }
    }
}

@Test func monthlySummaryConvertsMultiCurrencyTransactionsToBase() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let jan15 = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))

    let myrBank = Account(name: "MYR Bank", kind: .bank, currencyCode: "MYR")
    let sgdCard = Account(name: "SGD Card", kind: .creditCard, currencyCode: "SGD")
    let session = try LedgerSession(
        store: MemoryStore(),
        initial: Ledger(
            accounts: [myrBank, sgdCard],
            currencyCode: "MYR",
            exchangeRates: ["SGD": 3.50]
        )
    )

    // MYR expense: RM 100.00
    try session.savePurchase(Purchase(
        kind: .expense, title: "Groceries", category: "Food", accountID: myrBank.id,
        total: 10_000, date: jan15
    ))
    // SGD expense: S$20.00 (= RM 70.00), friend repays S$25.00 -> netCost = 0, surplus = S$5.00 (= RM 17.50)
    let friend = Share(name: "Lin", amount: 1_000)
    let sgdMeal = Purchase(
        kind: .expense, title: "Laksa", category: "Food", accountID: sgdCard.id,
        total: 2_000, date: jan15, shares: [friend]
    )
    try session.savePurchase(sgdMeal)
    #expect(session.ledger.outstanding == 3_500)
    #expect(session.ledger.outstandingShares.first?.remaining == 1_000)
    #expect(session.ledger.outstandingShares.first?.currencyCode == "SGD")
    try session.record(Repayment(shareID: friend.id, accountID: sgdCard.id, amount: 2_500, date: jan15), for: sgdMeal.id)

    // SGD income: S$100.00 (= RM 350.00)
    try session.savePurchase(Purchase(
        kind: .income, title: "Freelance", category: "Salary", accountID: sgdCard.id,
        total: 10_000, date: jan15
    ))

    // Cross-currency transfer should not count as spending or income
    try session.savePurchase(Purchase(
        kind: .transfer, title: "Fund SG", category: "Transfer",
        accountID: myrBank.id, destinationAccountID: sgdCard.id,
        total: 35_000, date: jan15, destinationTotal: 10_000
    ))

    let summary = session.ledger.summary(in: jan15, calendar: calendar)
    #expect(summary.paid == 17_000)       // RM 100 + RM 70
    #expect(summary.spent == 10_000)      // RM 100 + RM 0 (fully covered by repayment)
    #expect(summary.income == 36_750)     // RM 350 + RM 17.50 surplus
    #expect(summary.balance == 26_750)    // 36_750 - 10_000
}

@Test func crossCurrencyRepaymentCreditsReceivingAccountAndReversesOnUndo() throws {
    let sgdCard = Account(name: "SGD Card", kind: .creditCard, currencyCode: "SGD")
    let myrBank = Account(name: "MYR Bank", kind: .bank, openingBalance: 10_000, currencyCode: "MYR")
    let store = MemoryStore()
    let session = try LedgerSession(
        store: store,
        initial: Ledger(accounts: [sgdCard, myrBank], currencyCode: "MYR", exchangeRates: ["SGD": 3.50])
    )

    let friend = Share(name: "Mei", amount: 2_000) // S$20.00
    let dinner = Purchase(
        title: "Chili crab", category: "Food", accountID: sgdCard.id,
        total: 4_000, date: .now, shares: [friend], splitMethod: .equal
    )
    try session.savePurchase(dinner)

    // Receiving S$20.00 share into MYR Bank at 3.50 -> RM 70.00 credited
    let fxRepayment = Repayment(
        shareID: friend.id, accountID: myrBank.id, amount: 2_000, date: .now,
        creditedAmount: 7_000, exchangeRate: 3.50
    )
    try session.record(fxRepayment, for: dinner.id)

    #expect(session.ledger.balance(for: myrBank.id) == 17_000) // 10_000 + 7_000 (not +2_000)
    #expect(session.ledger.balance(for: sgdCard.id) == -4_000)
    #expect(session.ledger.purchases[0].repaid(for: friend.id) == 2_000)
    #expect(session.ledger.purchases[0].remaining(for: friend.id) == 0)
    #expect(session.ledger.purchases[0].netCost == 2_000)
    #expect(session.ledger.outstanding == 0)

    // Undo cleanly reverses both the credited MYR balance and the SGD share credit
    try session.undo(repaymentID: fxRepayment.id, for: dinner.id)
    #expect(session.ledger.balance(for: myrBank.id) == 10_000)
    #expect(session.ledger.purchases[0].repaid(for: friend.id) == 0)
    #expect(session.ledger.purchases[0].remaining(for: friend.id) == 2_000)
    #expect(session.ledger.purchases[0].netCost == 4_000)
}

@Test func crossCurrencyTransferAndRepaymentInvariantsRejectMissingFXAmounts() throws {
    let myrBank = Account(name: "MYR Bank", kind: .bank, currencyCode: "MYR")
    let sgdWallet = Account(name: "SGD Wallet", kind: .wallet, currencyCode: "SGD")
    let session = try LedgerSession(
        store: MemoryStore(),
        initial: Ledger(accounts: [myrBank, sgdWallet], currencyCode: "MYR")
    )

    // Cross-currency transfer without destinationTotal must fail
    let transferWithoutDest = Purchase(
        kind: .transfer, title: "Bad FX transfer", category: "Transfer",
        accountID: myrBank.id, destinationAccountID: sgdWallet.id,
        total: 10_000, date: .now, destinationTotal: nil
    )
    #expect(throws: LedgerError.self) { try session.savePurchase(transferWithoutDest) }

    // Cross-currency repayment without creditedAmount or with invalid creditedAmount/exchangeRate must fail
    let friend = Share(name: "Sam", amount: 1_000)
    let sgdExpense = Purchase(
        title: "Lunch", category: "Food", accountID: sgdWallet.id,
        total: 2_000, date: .now, shares: [friend]
    )
    try session.savePurchase(sgdExpense)

    let invalidRepayments: [Repayment] = [
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: nil, exchangeRate: 3.50),
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: 0, exchangeRate: 3.50),
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: -100, exchangeRate: 3.50),
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: 1_000_000_000_001, exchangeRate: 3.50),
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: 3_500, exchangeRate: 0),
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: 3_500, exchangeRate: -2.0),
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: 3_500, exchangeRate: .nan),
        Repayment(shareID: friend.id, accountID: myrBank.id, amount: 1_000, date: .now, creditedAmount: 3_500, exchangeRate: .infinity)
    ]
    for invalid in invalidRepayments {
        #expect(throws: LedgerError.self) { try session.record(invalid, for: sgdExpense.id) }
    }
    #expect(session.ledger.purchases[0].repayments.isEmpty)
}

@Test func softDeleteAccountWithTransactionsPreservesHistoryAndBlocksLastActiveAccount() throws {
    let bank = Account(name: "Maybank", kind: .bank, openingBalance: 50_000, currencyCode: "MYR")
    let card = Account(name: "Grab Card", kind: .creditCard, currencyCode: "MYR")
    let store = MemoryStore()
    let session = try LedgerSession(
        store: store,
        initial: Ledger(accounts: [bank, card], currencyCode: "MYR")
    )

    let friend = Share(name: "Ali", amount: 2_000)
    let dinner = Purchase(
        title: "Satay", category: "Food", accountID: card.id,
        total: 4_000, date: .now, shares: [friend]
    )
    try session.savePurchase(dinner)
    try session.record(Repayment(shareID: friend.id, accountID: bank.id, amount: 2_000, date: .now), for: dinner.id)

    #expect(session.ledger.canDeleteAccount(id: card.id) == true)
    #expect(session.ledger.canDeleteAccount(id: bank.id) == true)

    // Deleting an account with existing transactions succeeds via soft delete
    try session.deleteAccount(id: card.id)
    #expect(session.ledger.activeAccounts.map(\.id) == [bank.id])
    #expect(session.ledger.accounts.first(where: { $0.id == card.id })?.isDeleted == true)
    #expect(session.ledger.currency(for: card.id) == "MYR")
    #expect(session.ledger.balance(for: card.id) == -4_000)
    #expect(session.ledger.purchases.count == 1)

    // Persisted ledger reloads and validates cleanly with historical purchase referencing soft-deleted account
    let reloaded = try LedgerSession(store: store)
    #expect(reloaded.ledger.activeAccounts.map(\.id) == [bank.id])
    #expect(reloaded.ledger.purchases[0].accountID == card.id)

    // Deleting an already-deleted or unknown account fails with unknownAccount
    #expect(throws: LedgerError.unknownAccount) { try session.deleteAccount(id: card.id) }
    #expect(throws: LedgerError.unknownAccount) { try session.deleteAccount(id: UUID()) }

    // Editing a soft-deleted account fails with unknownAccount
    var staleCard = card
    staleCard.name = "Renamed"
    #expect(throws: LedgerError.unknownAccount) { try session.saveAccount(staleCard) }

    // Blocking deletion of the last remaining active account
    #expect(session.ledger.canDeleteAccount(id: bank.id) == false)
    #expect(throws: LedgerError.self) { try session.deleteAccount(id: bank.id) }

    // Recreating an active account with the same name as a soft-deleted account is allowed
    let recreated = Account(name: "grab card", kind: .creditCard, currencyCode: "MYR")
    try session.saveAccount(recreated)
    #expect(session.ledger.activeAccounts.count == 2)
    #expect(session.ledger.canDeleteAccount(id: bank.id) == true)
}

@Test func invalidCategoriesAreRejectedAtomically() throws {
    let session = try LedgerSession(store: MemoryStore())
    let start = session.ledger
    let food = start.categories[0]
    let invalid: [CategoryGroupDefinition] = [
        .init(kind: .expense, name: " fOoD ", icon: "tag"),
        .init(kind: .expense, name: " ", icon: "tag"),
        .init(kind: .expense, name: "X/Y", icon: "tag"),
        .init(kind: .expense, name: "X", icon: " "),
        .init(kind: .transfer, name: "X", icon: "tag"),
        .init(kind: .income, name: "X", icon: "tag", subcategories: ["a", " A"]),
        .init(id: food.id, kind: .income, name: "X", icon: "tag")
    ]
    for group in invalid {
        #expect(throws: LedgerError.self) { try session.addCategoryGroup(group) }
    }
    for child in [" lunch ", "A/B", " "] {
        #expect(throws: LedgerError.self) { try session.addSubcategory(child, toGroupID: food.id) }
    }
    #expect(throws: LedgerError.self) { try session.renameSubcategory(from: "Lunch", to: "COFFEE", inGroupID: food.id) }
    #expect(throws: LedgerError.self) { try session.updateCategoryGroup(id: food.id, name: "Bills", icon: "tag") }
    #expect(session.ledger == start)
    for groups in [[], [food], start.categories.filter { $0.kind == .income }] {
        #expect(throws: LedgerError.self) { try LedgerSession(store: MemoryStore(), initial: Ledger(categories: groups)) }
    }
}

@Test func categoryRenamesCascadeAndProtectDrafts() throws {
    let f = try Fixture()
    let session = f.session
    let group = try #require(session.ledger.categories.first { $0.name == "Transportation" })
    let trip = Purchase(title: "Trip", category: "Transportation/Subway", accountID: f.card.id, total: 200, date: .now)
    try session.savePurchase(trip)
    try session.savePurchase(Purchase(title: group.name, category: group.name, accountID: f.card.id, total: 100, date: .now))
    try session.savePurchase(Purchase(kind: .income, title: "Refund", category: trip.category, accountID: f.card.id, total: 100, date: .now))
    let before = session.ledger
    var draft = trip
    draft.total = 300
    let change = try session.renameSubcategory(from: "Subway", to: "MRT", inGroupID: group.id)
    change.syncDraft(&draft)
    #expect(draft.category == "Transportation/MRT")
    #expect(session.ledger.purchases[1].category == draft.category)
    #expect(session.ledger.purchases[2] == before.purchases[2])
    #expect(throws: LedgerError.staleEdit) { try session.savePurchase(trip) }
    try session.savePurchase(draft)
    let current = session.ledger
    let rename = try session.updateCategoryGroup(id: group.id, name: "Transit", icon: "bus.fill")
    rename.syncDraft(&draft)
    #expect(throws: LedgerError.staleEdit) { try session.savePurchase(draft) }
    #expect(session.ledger.purchases.map(\.category) == ["Food", "Transit/MRT", "Transit", trip.category])
    #expect(session.ledger.purchases[1].title == "Trip")
    #expect(session.ledger.purchases[2].title == "Transit")
    #expect(session.ledger.purchases[3] == before.purchases[3])
    #expect(throws: LedgerError.staleEdit) { try session.savePurchase(current.purchases[2]) }
}

@Test func categoryDeletionReassignsOnlyAffectedTransactions() throws {
    let f = try Fixture()
    let session = f.session
    let food = session.ledger.categories[0]
    try session.record(f.payment(100), for: f.bill.id)
    let lunch = Purchase(title: "Meal", category: "Food/Lunch", accountID: f.card.id, total: 200, date: .now)
    try session.savePurchase(lunch)
    try session.savePurchase(Purchase(title: "Meal", category: "Food/Dinner", accountID: f.card.id, total: 200, date: .now))
    for invalid in ["", "Food/Lunch", "Salary", "Food/Missing"] {
        #expect(throws: LedgerError.self) { try session.deleteSubcategory("Lunch", inGroupID: food.id, replacement: invalid) }
    }
    try session.deleteSubcategory("Lunch", inGroupID: food.id)
    #expect(session.ledger.purchases.map(\.category) == ["Food", "Food", "Food/Dinner"])
    #expect(throws: LedgerError.staleEdit) { try session.savePurchase(lunch) }
    let before = session.ledger
    for invalid in [nil, "", "Food", "Food/Dinner", "Salary", "Home/Missing"] {
        #expect(throws: LedgerError.self) { try session.deleteCategoryGroup(id: food.id, replacement: invalid) }
    }
    f.store.fail = true
    #expect(throws: MemoryStore.Failure.save) { try session.deleteCategoryGroup(id: food.id, replacement: "Home/Rent") }
    #expect(session.ledger == before)
    f.store.fail = false
    try session.deleteCategoryGroup(id: food.id, replacement: "Home/Rent")
    #expect(session.ledger.purchases.allSatisfy { $0.category == "Home/Rent" })
    #expect(session.ledger.purchases[0].repayments == before.purchases[0].repayments)
    #expect(throws: LedgerError.staleEdit) { try session.savePurchase(before.purchases[2]) }
    #expect(try LedgerSession(store: f.store).ledger == session.ledger)
}

@Test func customCategoriesReorderAndLastGroupProtection() throws {
    let expense = CategoryGroupDefinition(kind: .expense, name: "Other", icon: "tag")
    let income = CategoryGroupDefinition(kind: .income, name: "Other", icon: "star")
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(categories: [expense, income]))
    let custom = CategoryGroupDefinition(kind: .expense, name: "Projects", icon: "book")
    try session.addCategoryGroup(custom)
    try session.addSubcategory("Dev", toGroupID: custom.id)
    try session.addSubcategory("Design", toGroupID: custom.id)
    #expect(session.ledger.categories.last?.paths == ["Projects", "Projects/Dev", "Projects/Design"])
    for invalidSubs in [["Dev"], ["Dev", "Dev"], ["Dev", "Other"]] {
        #expect(throws: LedgerError.self) { try session.reorderSubcategories(invalidSubs, inGroupID: custom.id) }
    }
    try session.reorderSubcategories(["Design", "Dev"], inGroupID: custom.id)
    #expect(session.ledger.categories.last?.subcategories == ["Design", "Dev"])
    for ids in [[expense.id], [expense.id, expense.id], [income.id, expense.id]] {
        #expect(throws: LedgerError.self) { try session.reorderCategoryGroups(kind: .expense, ids: ids) }
    }
    try session.reorderCategoryGroups(kind: .expense, ids: [custom.id, expense.id])
    #expect(session.ledger.categories.map(\.id) == [custom.id, income.id, expense.id])
    try session.deleteCategoryGroup(id: custom.id)
    for group in [expense, income] {
        #expect(throws: LedgerError.self) { try session.deleteCategoryGroup(id: group.id) }
    }
}

@Test func categoryChangesFollowUnsavedDraftsAndExplicitReplacements() throws {
    let f = try Fixture()
    let session = f.session
    let food = session.ledger.categories[0]
    var draft = Purchase(title: "Cafe", category: "Food/Coffee", accountID: f.card.id, total: 500, date: .now)
    let remove = try session.deleteSubcategory("Coffee", inGroupID: food.id, replacement: "Food/Lunch")
    remove.syncDraft(&draft)
    #expect(draft.category == "Food/Lunch")
    try session.savePurchase(draft)
    let move = try session.deleteSubcategory("Lunch", inGroupID: food.id, replacement: "Home/Rent")
    move.syncDraft(&draft)
    #expect(draft.category == "Home/Rent")
    #expect(session.ledger.purchases.last?.category == draft.category)
    let rename = try session.updateCategoryGroup(id: food.id, name: "Dining", icon: "fork.knife")
    rename.syncDraft(&draft)
    #expect(draft.category == "Home/Rent")
}

@Test func archiveGuardsHistoryAndInvalidatesStaleEdits() throws {
    let f = try Fixture()
    let savings = Account(name: "Savings", kind: .savings)
    try f.session.saveAccount(savings)
    #expect(f.session.ledger.canArchiveAccount(id: f.card.id))
    try f.session.setAccountArchived(true, id: f.card.id)
    #expect(f.session.ledger.activeAccounts == [savings])
    #expect(f.session.ledger.balance(for: f.card.id) == -2_000)
    #expect(throws: LedgerError.self) { try f.session.setAccountArchived(true, id: savings.id) }
    #expect(throws: LedgerError.self) { try f.session.deleteAccount(id: savings.id) }
    var stale = f.card
    stale.name = "New name"
    #expect(throws: LedgerError.staleEdit) { try f.session.saveAccount(stale) }
    try f.session.setAccountArchived(false, id: f.card.id)
    #expect(f.session.ledger.activeAccounts.map(\.id) == [f.card.id, savings.id])
    try f.session.setAccountArchived(true, id: f.card.id)
    try f.session.deleteAccount(id: f.card.id)
    #expect(throws: LedgerError.unknownAccount) { try f.session.setAccountArchived(false, id: f.card.id) }
    let reopened = try LedgerSession(store: f.store)
    #expect(reopened.ledger.visibleAccounts == [savings])
    #expect(reopened.ledger.purchases == [f.bill])
}

@Test func reorderRequiresExactActiveIDsAndPersistsOnlyOnSuccess() throws {
    let store = MemoryStore()
    let bank = Account(name: "Bank", kind: .bank)
    let archived = Account(name: "Fund", kind: .investment, isArchived: true)
    let deleted = Account(name: "Old", kind: .cash, isDeleted: true)
    let loan = Account(name: "Loan", kind: .loan)
    let initial = Ledger(accounts: [bank, archived, deleted, loan])
    let session = try LedgerSession(store: store, initial: initial)
    for ids in [[bank.id], [bank.id, bank.id], [loan.id, archived.id], [deleted.id, bank.id], [UUID(), loan.id]] {
        #expect(throws: LedgerError.self) { try session.reorderAccounts(ids: ids) }
    }
    store.fail = true
    #expect(throws: MemoryStore.Failure.self) { try session.reorderAccounts(ids: [loan.id, bank.id]) }
    #expect(session.ledger == initial)
    store.fail = false
    try session.reorderAccounts(ids: [loan.id, bank.id])
    let reopened = try LedgerSession(store: store)
    #expect(reopened.ledger.accounts == [loan, archived, deleted, bank])
    #expect(reopened.ledger.activeAccounts == [loan, bank])
}

@Test func accountEndingValidationIsAtomic() throws {
    let session = try LedgerSession(store: MemoryStore())
    var account = Account(name: "Savings", kind: .savings, institution: " DBS ", last4: " 0A12 ")
    try session.saveAccount(account)
    for suffix in ["12345", "A-12", "1 2"] {
        account.last4 = suffix
        #expect(throws: LedgerError.self) { try session.saveAccount(account) }
        #expect(session.ledger.accounts.first?.last4 == "0A12")
    }
    #expect(session.ledger.accounts.first?.institution == "DBS")
}

@Test func tagValidationAndRepaidEdits() throws {
    let f = try Fixture()
    try f.session.record(f.payment(700), for: f.bill.id)
    var bill = f.session.ledger.purchases[0]
    #expect(bill.tags.isEmpty)
    for invalid in [[""], [" "], [" work"], ["trip "], ["#Work"], ["a", "A"], [String(repeating: "x", count: 33)]] {
        bill.tags = invalid
        #expect(throws: LedgerError.self) { try f.session.savePurchase(bill) }
    }
    bill.tags = ["Trip"]
    try f.session.savePurchase(bill)
    let saved = try LedgerSession(store: f.store).ledger.purchases[0]
    #expect(saved.tags == ["Trip"])
    #expect(saved.repaidTotal == 700)
}

@Test func monthStartDayValidationAndPersistence() throws {
    let store = MemoryStore()
    let session = try LedgerSession(store: store)
    #expect(session.ledger.monthStartDay == 1)
    for day in 1...28 {
        try session.setMonthStartDay(day)
        #expect(session.ledger.monthStartDay == day)
    }
    for day in [0, 29] {
        #expect(throws: LedgerError.self) { try session.setMonthStartDay(day) }
        #expect(throws: LedgerError.self) { try LedgerSession(store: MemoryStore(), initial: Ledger(monthStartDay: day)) }
    }
    #expect(try LedgerSession(store: store).ledger.monthStartDay == 28)
}

private let cycleCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = Locale(identifier: "en_US")
    calendar.timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")!
    return calendar
}()

private func midnight(_ year: Int, _ month: Int, _ day: Int) -> Date {
    cycleCalendar.date(from: DateComponents(year: year, month: month, day: day))!
}

@Test func financialMonthBoundariesAndLabels() {
    let calendar = cycleCalendar
    let december = midnight(2026, 12, 25)
    let january = midnight(2027, 1, 25)
    let regular = Ledger()
    #expect(regular.monthInterval(containing: december, calendar: calendar) ==
            DateInterval(start: midnight(2026, 12, 1), end: midnight(2027, 1, 1)))
    #expect(regular.monthLabel(containing: december, calendar: calendar) == "December 2026")
    #expect(regular.shiftedMonth(from: december, by: 1, calendar: calendar) == midnight(2027, 1, 1))
    let bank = Account(name: "Bank", kind: .bank)
    let dates = [december.addingTimeInterval(-1), december, january.addingTimeInterval(-0.1), january]
    let entries = dates.map { Purchase(title: "Ride", category: "Bus", accountID: bank.id, total: 100, date: $0) }
    let ledger = Ledger(accounts: [bank], purchases: entries, monthStartDay: 25)
    #expect(ledger.monthInterval(containing: december, calendar: calendar) == DateInterval(start: december, end: january))
    #expect(ledger.summary(in: dates[2], calendar: calendar).purchases == [entries[2], entries[1]])
    #expect(ledger.shiftedMonth(from: dates[2], by: 1, calendar: calendar) == january)
    #expect(ledger.shiftedMonth(from: january, by: -1, calendar: calendar) == december)
    #expect(ledger.monthLabel(containing: dates[0], calendar: calendar) == "25 Nov – 24 Dec 2026")
    #expect(ledger.monthLabel(containing: december, calendar: calendar) == "25 Dec 2026 – 24 Jan 2027")
    let february = Ledger(monthStartDay: 28)
    for year in [2024, 2025] {
        let start = midnight(year, 2, 28)
        let end = midnight(year, 3, 28)
        #expect(february.monthInterval(containing: start, calendar: calendar) == DateInterval(start: start, end: end))
        #expect(february.shiftedMonth(from: end, by: -1, calendar: calendar) == start)
    }
    #expect(february.monthInterval(containing: midnight(2024, 2, 29), calendar: calendar).start == midnight(2024, 2, 28))
}

@Test func globalSearchCombinesFiltersAndUsesGrossBoundsWithNetTotals() {
    let bank = Account(name: "Checking", kind: .bank)
    let wallet = Account(name: "Purse", kind: .wallet, currencyCode: "SGD")
    let savings = Account(name: "Reserve", kind: .savings)
    let friend = Share(name: "Riley", amount: 80)
    let day = midnight(2026, 12, 25)
    let ride = Purchase(title: "Airport", category: "Transportation/Bus", accountID: wallet.id, total: 200,
                        date: day.addingTimeInterval(86399), shares: [friend],
                        repayments: [Repayment(shareID: friend.id, accountID: bank.id, amount: 50, date: day, creditedAmount: 100)],
                        tags: ["Trip", "Work"])
    let other = Share(name: "Jamie", amount: 100)
    let taxi = Purchase(title: "Cab", category: "Transportation/Taxi", accountID: bank.id, total: 100,
                        date: day, shares: [other],
                        repayments: [Repayment(shareID: other.id, accountID: bank.id, amount: 125, date: day)], tags: ["trip"])
    let pay = Purchase(kind: .income, title: "Pay", category: "Salary", accountID: wallet.id, total: 300,
                       date: day.addingTimeInterval(86400), tags: ["Annual"])
    let move = Purchase(kind: .transfer, title: "Deposit", category: "Transfer", accountID: bank.id,
                        destinationAccountID: savings.id, total: 1000, date: day.addingTimeInterval(-1))
    let ledger = Ledger(accounts: [bank, wallet, savings], purchases: [ride, taxi, pay, move], exchangeRates: ["SGD": 2])
    func search(_ filter: TransactionFilter) -> TransactionSearchResult {
        ledger.searchTransactions(filter, calendar: cycleCalendar)
    }
    let all = search(.init())
    #expect(all.purchases == [pay, ride, taxi, move])
    #expect(all.totalSpent == 300)
    #expect(all.totalIncome == 625)
    #expect(ledger.allTags == ["Annual", "Trip", "Work"])
    for query in ["airport", "BUS", "transportation bus", "#work", "RilEY"] {
        #expect(search(.init(query: query)).purchases == [ride])
    }
    #expect(search(.init(query: "Purse")).purchases == [pay, ride])
    #expect(search(.init(query: "Reserve")).purchases == [move])
    #expect(search(.init(query: "income")).purchases == [pay])
    #expect(search(.init(accountIDs: [bank.id])).purchases == [ride, taxi, move])
    #expect(search(.init(accountIDs: [savings.id])).purchases == [move])
    #expect(search(.init(kinds: [.income, .transfer])).purchases == [pay, move])
    #expect(search(.init(category: "Transportation")).purchases == [ride, taxi])
    #expect(search(.init(category: "Transportation/Taxi")).purchases == [taxi])
    #expect(search(.init(category: "Transport")).purchases.isEmpty)
    #expect(search(.init(tag: "TRIP")).purchases == [ride, taxi])
    #expect(search(.init(tag: "tri")).purchases.isEmpty)
    #expect(search(.init(startDate: ride.date, endDate: day)).purchases == [ride, taxi])
    #expect(search(.init(minAmount: 401)).purchases == [pay, move])
    #expect(search(.init(maxAmount: 399)).purchases == [taxi])
    let combined = search(.init(query: "Riley", kinds: [.expense], accountIDs: [bank.id], category: "Transportation",
                                tag: "trip", startDate: day, endDate: day, minAmount: 400, maxAmount: 400))
    #expect(combined.purchases == [ride])
    #expect(combined.totalSpent == 300)
    #expect(combined.totalIncome == 0)
}

@Test func clearTransactionsPreservesLedgerConfiguration() throws {
    let f = try Fixture()
    try f.session.record(f.payment(200), for: f.bill.id)
    try f.session.setMonthStartDay(24)
    try f.session.setExchangeRate(1.25, for: "EUR")
    let before = f.session.ledger
    try f.session.clearTransactions()
    let after = f.session.ledger
    #expect(after.purchases.isEmpty)
    #expect(after.accounts == before.accounts)
    #expect(after.categories == before.categories)
    #expect(after.currencyCode == before.currencyCode)
    #expect(after.exchangeRates == before.exchangeRates)
    #expect(after.monthStartDay == 24)
    #expect(f.store.data == after)
    #expect(throws: LedgerError.self) { try f.session.savePurchase(f.bill) }
}

@Test func replaceLedgerPublishesOnlyAfterSuccessfulSave() throws {
    let f = try Fixture()
    let before = f.session.ledger
    let replacement = Ledger(currencyCode: "MYR")
    #expect(throws: LedgerError.self) { try f.session.replaceLedger(Ledger(monthStartDay: 29)) }
    #expect(f.store.data == before)
    #expect(f.session.ledger == before)
    f.store.fail = true
    #expect(throws: MemoryStore.Failure.save) { try f.session.replaceLedger(replacement) }
    #expect(f.store.data == before)
    #expect(f.session.ledger == before)
    f.store.fail = false
    try f.session.replaceLedger(replacement)
    #expect(f.store.data == replacement)
    #expect(f.session.ledger == replacement)
}

@Test func installmentPostingIsAtomicAndIdempotentAcrossReloads() throws {
    let account = Account(name: "Card", kind: .creditCard)
    let store = MemoryStore()
    let session = try LedgerSession(store: store, initial: Ledger(accounts: [account]))
    let jan = midnight(2026, 1, 31)
    let feb = midnight(2026, 2, 28)
    let mar = midnight(2026, 3, 31)
    let plan = RecurringSchedule(scheduleType: .installment, title: "Phone", category: "Bills/Phone",
                                 accountID: account.id, amount: 9_000, anchorDay: 31, nextDueDate: jan, totalInstallments: 3)
    try session.saveSchedule(plan)
    let initial = session.ledger
    store.fail = true
    #expect(throws: MemoryStore.Failure.save) {
        try session.postDueOccurrence(scheduleID: plan.id, occurrenceDate: jan, calendar: cycleCalendar)
    }
    #expect(session.ledger == initial)
    #expect(store.data == initial)
    store.fail = false
    let adjustedDate = midnight(2026, 2, 2)
    let first = try session.postDueOccurrence(scheduleID: plan.id, occurrenceDate: jan, overrideAmount: 9_125,
                                               overrideDate: adjustedDate, calendar: cycleCalendar)
    #expect(first.date == adjustedDate)
    #expect(first.total == 9_125)
    #expect(session.ledger.schedules[0].nextDueDate == feb)
    #expect(session.ledger.schedules[0].progressLabel == "1/3 · 2 left")
    #expect(session.ledger.schedules[0].handledOccurrenceKeys == ["2026-01-31"])
    #expect(throws: LedgerError.staleEdit) { try session.saveSchedule(plan) }

    let reloaded = try LedgerSession(store: store)
    let retry = try reloaded.postDueOccurrence(scheduleID: plan.id, occurrenceDate: jan.addingTimeInterval(3600),
                                               calendar: cycleCalendar)
    #expect(first == retry)
    #expect(reloaded.ledger.purchases.count == 1)
    let second = try reloaded.postDueOccurrence(scheduleID: plan.id, occurrenceDate: feb, calendar: cycleCalendar)
    #expect(second.total == plan.amount)
    #expect(reloaded.ledger.schedules[0].nextDueDate == mar)
    try reloaded.postDueOccurrence(scheduleID: plan.id, occurrenceDate: mar, calendar: cycleCalendar)
    try reloaded.postDueOccurrence(scheduleID: plan.id, occurrenceDate: mar, calendar: cycleCalendar)
    let completed = reloaded.ledger.schedules[0]
    #expect(!completed.isActive)
    #expect(completed.remainingInstallments == 0)
    #expect(reloaded.ledger.purchases.count == 3)
    #expect(reloaded.ledger.balance(for: account.id) == -27_125)
    try reloaded.deleteSchedule(id: plan.id)
    #expect(store.data.schedules.isEmpty)
    #expect(store.data.purchases == reloaded.ledger.purchases)
    #expect(store.data.purchases.count == 3)
    #expect(throws: LedgerError.self) { try reloaded.saveSchedule(completed) }
}

@Test func skipAdvancesOnlyTheScheduledDayAndRespectsInclusiveEnd() throws {
    let f = try Fixture()
    let jan = midnight(2026, 1, 31)
    let feb = midnight(2026, 2, 28)
    let schedule = RecurringSchedule(scheduleType: .installment, title: "Laptop", category: "Other",
                                     accountID: f.card.id, amount: 1000, anchorDay: 31,
                                     nextDueDate: jan, endDate: feb, totalInstallments: 3)
    try f.session.saveSchedule(schedule)
    #expect(throws: LedgerError.staleEdit) {
        try f.session.skipDueOccurrence(scheduleID: schedule.id, occurrenceDate: feb, calendar: cycleCalendar)
    }
    for _ in 0..<2 {
        try f.session.skipDueOccurrence(scheduleID: schedule.id, occurrenceDate: jan, calendar: cycleCalendar)
    }
    let advanced = f.session.ledger.schedules[0]
    #expect(advanced.nextDueDate == feb)
    #expect(advanced.remainingInstallments == 3)
    #expect(advanced.isActive)
    #expect(f.session.ledger.purchases == [f.bill])
    #expect(throws: LedgerError.staleEdit) {
        try f.session.postDueOccurrence(scheduleID: schedule.id, occurrenceDate: jan, calendar: cycleCalendar)
    }
    try f.session.skipDueOccurrence(scheduleID: schedule.id, occurrenceDate: feb, calendar: cycleCalendar)
    #expect(!f.store.data.schedules[0].isActive)
    #expect(f.store.data.purchases == [f.bill])
}

@Test func autoPostCatchesUpThroughTodayAndLeavesManualAndPausedPlansAlone() throws {
    let f = try Fixture()
    let start = midnight(2026, 1, 31)
    let end = midnight(2026, 3, 31)
    for (name, autoPost, active) in [("Salary", true, true), ("Bonus", false, true), ("Paused", true, false)] {
        try f.session.saveSchedule(RecurringSchedule(kind: .income, title: name, category: "Salary",
                                                     accountID: f.card.id, amount: 10_000, anchorDay: 31,
                                                     nextDueDate: start, endDate: end, autoPost: autoPost, isActive: active))
    }
    let posted = try f.session.processAutoPostSchedules(asOf: end, calendar: cycleCalendar)
    #expect(posted.map(\.date) == [start, midnight(2026, 2, 28), end])
    #expect(posted.allSatisfy { $0.kind == .income && $0.title == "Salary" })
    #expect(!f.store.data.schedules[0].isActive)
    #expect(try f.session.processAutoPostSchedules(asOf: end, calendar: cycleCalendar).isEmpty)
    #expect(f.store.data.schedules[1].nextDueDate == start)
    #expect(f.store.data.schedules[2].nextDueDate == start)
    #expect(f.store.data.purchases.count == 4)
}

@Test func dueQueueUsesLocalDaysSortedWithinInclusiveWindow() throws {
    let f = try Fixture()
    for day in [17, 12, 5, 18, 1, 10, 9] {
        let due = midnight(2026, 3, day).addingTimeInterval(23 * 3600)
        try f.session.saveSchedule(RecurringSchedule(title: String(day), category: "Food", accountID: f.card.id,
                                                     amount: 100, anchorDay: day, nextDueDate: due, isActive: day != 9))
    }
    let now = midnight(2026, 3, 10)
    let queue = f.session.ledger.dueQueue(asOf: now, calendar: cycleCalendar)
    #expect(queue.overdue.map(\.schedule.title) == ["1", "5"])
    #expect(queue.dueToday.map(\.schedule.title) == ["10"])
    #expect(queue.dueNow.map(\.status) == [.overdue, .overdue, .dueToday])
    #expect(queue.upcoming.map(\.status) == [.upcoming(daysUntil: 2), .upcoming(daysUntil: 7)])
    #expect(f.session.ledger.dueQueue(asOf: now, upcomingWindowDays: 0, calendar: cycleCalendar).upcoming.isEmpty)
}

@Test func scheduledTransfersValidateAndApplyExactAdjustedCredit() throws {
    let f = try Fixture()
    let wallet = Account(name: "Wallet", kind: .wallet, currencyCode: "MYR")
    try f.session.saveAccount(wallet)
    var transfer = RecurringSchedule(kind: .transfer, title: "Top up", category: "Transfer",
                                     accountID: f.card.id, destinationAccountID: f.card.id,
                                     amount: 5000, anchorDay: 1, nextDueDate: midnight(2026, 1, 1))
    #expect(throws: LedgerError.self) { try f.session.saveSchedule(transfer) }
    transfer.destinationAccountID = wallet.id
    #expect(throws: LedgerError.self) { try f.session.saveSchedule(transfer) }
    transfer.destinationAmount = 22_000
    try f.session.saveSchedule(transfer)
    let before = f.session.ledger
    #expect(throws: LedgerError.self) {
        try f.session.postDueOccurrence(scheduleID: transfer.id, occurrenceDate: transfer.nextDueDate,
                                        overrideDestinationAmount: 0, calendar: cycleCalendar)
    }
    #expect(f.session.ledger == before)
    let result = try f.session.postDueOccurrence(scheduleID: transfer.id, occurrenceDate: transfer.nextDueDate,
                                                 overrideAmount: 4900, overrideDestinationAmount: 21_123, calendar: cycleCalendar)
    #expect(result.total == 4900)
    #expect(result.destinationTotal == 21_123)
    #expect(f.session.ledger.balance(for: wallet.id) == 21_123)
    #expect(f.session.ledger.schedules[0].destinationAmount == 22_000)
    try f.session.setAccountArchived(true, id: wallet.id)
    #expect(!f.store.data.schedules[0].isActive)
}

@Test func scheduleValidationAndRevisionConflictsAreAtomic() throws {
    let f = try Fixture()
    let plan = RecurringSchedule(scheduleType: .installment, title: "Rent", category: "Home/Rent",
                                 accountID: f.card.id, amount: 100, anchorDay: 1,
                                 nextDueDate: midnight(2026, 1, 1), totalInstallments: 3)
    for invalid in [
        { (item: inout RecurringSchedule) in item.anchorDay = 32 },
        { $0.amount = 0 }, { $0.accountID = UUID() }, { $0.totalInstallments = nil },
        { $0.totalInstallments = 1 }, { $0.reminderLeadDays = 2 }
    ] {
        var draft = plan
        invalid(&draft)
        #expect(throws: LedgerError.self) { try f.session.saveSchedule(draft) }
    }
    #expect(f.store.data.schedules.isEmpty)
    #expect(throws: LedgerError.self) {
        try f.session.replaceLedger(Ledger(accounts: [f.card], schedules: [plan, plan]))
    }
    try f.session.saveSchedule(plan)
    var newer = plan
    newer.title = "Office rent"
    try f.session.saveSchedule(newer)
    #expect(throws: LedgerError.staleEdit) { try f.session.saveSchedule(plan) }
    #expect(f.store.data.schedules.first?.title == "Office rent")
}

@Test func monthlyCommitmentsIncludeOnlyActiveExpensesInBaseCurrency() throws {
    let usd = Account(name: "USD", kind: .cash)
    let eur = Account(name: "EUR", kind: .cash, currencyCode: "EUR")
    let session = try LedgerSession(store: MemoryStore(), initial: Ledger(accounts: [usd, eur], exchangeRates: ["EUR": 1.25]))
    let start = midnight(2026, 4, 1)
    let rent = RecurringSchedule(title: "Home/Rent", category: "Home/Rent", accountID: eur.id,
                                 amount: 10_000, anchorDay: 1, nextDueDate: start)
    try session.saveSchedule(rent)
    try session.saveSchedule(RecurringSchedule(title: "Groceries", category: "Food", accountID: usd.id, amount: 300,
                                               cadence: .weekly, anchorDay: 1, nextDueDate: start))
    try session.saveSchedule(RecurringSchedule(kind: .income, title: "Salary", category: "Salary", accountID: usd.id,
                                               amount: 50_000, anchorDay: 1, nextDueDate: start))
    try session.saveSchedule(RecurringSchedule(title: "Gym", category: "Health", accountID: usd.id,
                                               amount: 2000, anchorDay: 1, nextDueDate: start, isActive: false))
    #expect(session.ledger.monthlyCommittedSpend() == 13_800)
    let home = try #require(session.ledger.categories.first { $0.name == "Home" })
    try session.renameSubcategory(from: "Rent", to: "Housing", inGroupID: home.id)
    #expect(throws: LedgerError.staleEdit) { try session.saveSchedule(rent) }
    let posted = try session.postDueOccurrence(scheduleID: rent.id, occurrenceDate: start, calendar: cycleCalendar)
    #expect(posted.category == "Home/Housing")
    #expect(posted.title == "Home/Housing")
    try session.deletePurchase(id: posted.id)
    #expect(throws: LedgerError.staleEdit) {
        try session.postDueOccurrence(scheduleID: rent.id, occurrenceDate: start, calendar: cycleCalendar)
    }
    #expect(session.ledger.purchases.isEmpty)
    // Deleting a category group referenced only by a schedule requires an explicit replacement
    let health = try #require(session.ledger.categories.first { $0.name == "Health" })
    #expect(throws: LedgerError.self) { try session.deleteCategoryGroup(id: health.id) }
    try session.deleteCategoryGroup(id: health.id, replacement: "Other")
    #expect(session.ledger.schedules.last?.category == "Other")
}

@Test func budgetValidationRejectsInvalidLimitsScopesAndDuplicateIDsAtomically() throws {
    let f = try Fixture()
    let overall = Budget(limit: 1_000_00)
    let food = Budget(category: "Food", limit: 200_00)
    try f.session.saveBudget(overall)
    try f.session.saveBudget(food)
    let before = f.session.ledger
    let invalid = [
        Budget(category: "Home", limit: 0), Budget(category: "Home", limit: -1),
        Budget(category: "Home", limit: 1_000_000_000_001), Budget(limit: 1),
        Budget(category: "fOoD", limit: 1), Budget(category: "Food/Coffee", limit: 1),
        Budget(category: "", limit: 1), Budget(category: " Home ", limit: 1),
        Budget(category: "Salary", limit: 1), Budget(category: "Missing", limit: 1),
        Budget(id: f.bill.id, category: "Bills", limit: 1)
    ]
    for draft in invalid {
        #expect(throws: LedgerError.self) { try f.session.saveBudget(draft) }
    }
    let duplicate = Budget(id: overall.id, category: "Home", limit: 1)
    #expect(throws: LedgerError.self) { try f.session.replaceLedger(Ledger(budgets: [overall, duplicate])) }
    #expect(f.session.ledger == before)
    #expect(f.store.data == before)

    var updated = food
    updated.limit = 300_00
    try f.session.saveBudget(updated)
    #expect(throws: LedgerError.staleEdit) { try f.session.saveBudget(food) }
    f.store.fail = true
    #expect(throws: MemoryStore.Failure.save) { try f.session.deleteBudget(id: overall.id) }
    #expect(f.session.ledger.budgets.map(\.limit) == [1_000_00, 300_00])
    f.store.fail = false
    try f.session.deleteBudget(id: overall.id)
    let reopened = try LedgerSession(store: f.store)
    #expect(throws: LedgerError.staleEdit) { try reopened.saveBudget(overall) }
    #expect(reopened.ledger.budgets.map(\.id) == [food.id])
}

@Test func budgetsFollowExpenseParentsAndRetireOnRemoval() throws {
    let f = try Fixture()
    let session = f.session
    let food = try #require(session.ledger.categories.first { $0.name == "Food" })
    let income = CategoryGroupDefinition(kind: .income, name: "Food", icon: "banknote")
    try session.addCategoryGroup(income)
    let budget = Budget(category: "food", limit: 500_00)
    let overall = Budget(limit: 1_500_00)
    try session.saveBudget(budget)
    try session.saveBudget(overall)
    try session.updateCategoryGroup(id: income.id, name: "Dining", icon: income.icon)
    try session.deleteSubcategory("Lunch", inGroupID: food.id)
    #expect(session.ledger.budgets == [budget, overall])
    try session.updateCategoryGroup(id: food.id, name: " Dining ", icon: food.icon)
    try session.deleteCategoryGroup(id: income.id)
    let renamed = try #require(session.ledger.budgets.first)
    #expect(renamed.category == "Dining")
    #expect(renamed.id == budget.id)
    #expect(throws: LedgerError.staleEdit) { try session.saveBudget(budget) }
    #expect(throws: LedgerError.self) { try session.deleteCategoryGroup(id: food.id) }
    #expect(session.ledger.budgets == [renamed, overall])
    try session.deleteCategoryGroup(id: food.id, replacement: "Home")
    #expect(session.ledger.purchases.first?.category == "Home")
    #expect(session.ledger.budgets == [overall])
    #expect(throws: LedgerError.staleEdit) { try session.saveBudget(renamed) }
}

@Test func budgetsConvertWithTheBaseCurrencyAndInvalidateOldDrafts() throws {
    let budget = Budget(limit: 350_00)
    let ledger = Ledger(currencyCode: "MYR", exchangeRates: ["SGD": 3.5], budgets: [budget])
    let session = try LedgerSession(store: MemoryStore(), initial: ledger)
    try session.changeCurrency("SGD")
    #expect(session.ledger.budgets.first?.limit == 100_00)
    #expect(throws: LedgerError.staleEdit) { try session.saveBudget(budget) }
}

@Test func budgetPaceIncludesTodayAndClampsToTheFinancialMonth() throws {
    let start = midnight(2026, 12, 25)
    let end = midnight(2027, 1, 25)
    let ledger = Ledger(monthStartDay: 25, budgets: [Budget(limit: 500_00)])
    func progress(_ today: Date) throws -> BudgetProgress {
        try #require(ledger.budgetProgress(in: start, asOf: today, calendar: cycleCalendar).first)
    }
    #expect(try progress(start.addingTimeInterval(-1)).remainingDaysIncludingToday == 31)
    let midday = try progress(midnight(2027, 1, 2).addingTimeInterval(43_200))
    #expect(midday.remainingDaysIncludingToday == 23)
    #expect(midday.dailyAllowance == 21_74)
    #expect(try progress(end.addingTimeInterval(-1)).dailyAllowance == 500_00)
    #expect(try progress(end).remainingDaysIncludingToday == 0)
    #expect(try progress(end).dailyAllowance == 0)
    let penny = Ledger(monthStartDay: 25, budgets: [Budget(limit: 1)])
    #expect(penny.budgetProgress(in: start, asOf: midnight(2027, 1, 23), calendar: cycleCalendar).first?.dailyAllowance == 1)
}

@Test func budgetAlertsStartAtExactThresholds() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let date = midnight(2026, 7, 11)
    let cases: [(Int64, BudgetAlertLevel)] = [
        (69_99, .onTrack), (70_00, .warning70), (89_99, .warning70),
        (90_00, .nearLimit90), (99_99, .nearLimit90), (100_00, .overBudget100), (120_00, .overBudget100)
    ]
    for (cost, level) in cases {
        let item = Purchase(title: "Coffee", category: "Food/Coffee", accountID: bank.id, total: cost, date: date)
        let ledger = Ledger(accounts: [bank], purchases: [item], budgets: [Budget(category: "Food", limit: 100_00)])
        let progress = try #require(ledger.budgetProgress(in: date, asOf: date, calendar: cycleCalendar).first)
        #expect(progress.alertLevel == level)
        #expect(progress.remaining == 100_00 - cost)
        if cost >= 100_00 { #expect(progress.dailyAllowance == 0) }
    }
}

@Test func insightsRollUpNetCostsByParentAndUseFinancialMonthsForCashFlow() throws {
    let bank = Account(name: "Bank", kind: .bank, currencyCode: "MYR")
    let card = Account(name: "Card", kind: .creditCard, currencyCode: "SGD")
    let start = midnight(2026, 12, 25)
    let end = midnight(2027, 1, 25)
    let friend = Share(name: "Sam", amount: 400)
    let ride = Purchase(title: "Airport", category: "Transportation/Taxi", accountID: card.id, total: 1_000,
                        date: start, shares: [friend], repayments: [
                            Repayment(shareID: friend.id, accountID: bank.id, amount: 400, date: end, creditedAmount: 1_200)
                        ])
    let bus = Purchase(title: "Commute", category: "Transportation/Bus", accountID: bank.id, total: 900,
                       date: end.addingTimeInterval(-1))
    let meal = Purchase(title: "Dinner", category: "Food", accountID: bank.id, total: 900, date: start)
    let other = Share(name: "Lee", amount: 100)
    let covered = Purchase(title: "Lunch", category: "Food/Lunch", accountID: card.id, total: 200, date: start,
                           shares: [other], repayments: [
                               Repayment(shareID: other.id, accountID: card.id, amount: 250, date: end)
                           ])
    let salary = Purchase(kind: .income, title: "Pay", category: "Salary", accountID: card.id, total: 2_000, date: start)
    let transfer = Purchase(kind: .transfer, title: "Deposit", category: "Transfer", accountID: bank.id,
                            destinationAccountID: card.id, total: 6_000, date: start, destinationTotal: 2_000)
    let prior = Purchase(title: "Earlier", category: "Food", accountID: bank.id, total: 50, date: start.addingTimeInterval(-1))
    let later = Purchase(title: "Later", category: "Food", accountID: bank.id, total: 60, date: end)
    let ledger = Ledger(accounts: [bank, card], purchases: [ride, bus, meal, covered, salary, transfer, prior, later],
                        currencyCode: "MYR", exchangeRates: ["SGD": 3], monthStartDay: 25,
                        budgets: [Budget(category: "Transportation", limit: 5_400), Budget(limit: 10_000),
                                  Budget(category: "food", limit: 1_000)])
    let month = midnight(2027, 1, 1)
    let budgets = ledger.budgetProgress(in: month, asOf: month, calendar: cycleCalendar)
    #expect(budgets.map(\.budget.category) == [nil, "food", "Transportation"])
    #expect(budgets.map(\.spent) == [3_600, 900, 2_700])
    #expect(budgets.map(\.fractionUsed) == [0.36, 0.9, 0.5])
    let categories = ledger.categoryBreakdown(in: month, calendar: cycleCalendar)
    #expect(categories.map(\.parent) == ["Transportation", "Food"])
    #expect(categories.map(\.spent) == [2_700, 900])
    #expect(categories.map(\.shareOfTotal) == [0.75, 0.25])
    let transit = try #require(categories.first)
    #expect(transit.transactionCount == 2)
    #expect(transit.purchases == [bus, ride])
    #expect(transit.subcategories.map(\.name) == ["Taxi", "Bus"])
    #expect(transit.subcategories.map(\.spent) == [1_800, 900])
    #expect(transit.subcategories.first?.shareOfParent == 2.0 / 3.0)
    #expect(transit.subcategories.first?.purchases == [ride])
    #expect(categories.last?.purchases == [meal])

    let trend = ledger.cashFlowTrend(endingIn: month, calendar: cycleCalendar)
    #expect(trend.map(\.label) == ["Jul", "Aug", "Sep", "Oct", "Nov", "Dec"])
    #expect(trend.map(\.spent) == [0, 0, 0, 0, 50, 3_600])
    #expect(trend.last?.monthStart == start)
    #expect(trend.last?.income == 6_150)
    #expect(trend.last?.net == 2_550)
    let year = ledger.cashFlowTrend(endingIn: end, months: 12, calendar: cycleCalendar)
    #expect(year.count == 12)
    #expect(year.first?.monthStart == midnight(2026, 2, 25))
    #expect(year.last?.spent == 60)
    #expect(Array(year.dropLast().suffix(6)) == trend)
}

@Test func breakdownSeparatesDirectExpensesAndNormalizesLargeConvertedTotals() throws {
    let card = Account(name: "Card", kind: .creditCard, currencyCode: "SGD")
    let date = midnight(2026, 7, 11)
    let items = ["Food", "Food/Coffee", "Home", "Home/Rent"].map {
        Purchase(title: $0, category: $0, accountID: card.id, total: 1_000, date: date)
    }
    let ledger = Ledger(accounts: [card], purchases: items, exchangeRates: ["SGD": 1e17])
    let groups = ledger.categoryBreakdown(in: date, calendar: cycleCalendar)
    #expect(groups.map(\.shareOfTotal) == [0.5, 0.5])
    let food = try #require(groups.first { $0.parent == "Food" })
    #expect(food.spent == .max)
    #expect(food.subcategories.map(\.fullCategory) == ["Food", "Food/Coffee"])
    #expect(food.subcategories.map(\.shareOfParent) == [0.5, 0.5])
    #expect(food.subcategories.first?.purchases == [items[0]])
    #expect(ledger.categoryBreakdown(in: midnight(2026, 8, 1), calendar: cycleCalendar).isEmpty)
}
