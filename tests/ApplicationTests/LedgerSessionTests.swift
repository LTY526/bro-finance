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
        bill = Purchase(title: "Meal", category: "Food", accountID: card.id,
                        total: 1000, date: .now, shares: [friend])
        try session.saveAccount(card)
        try session.savePurchase(bill)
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

@Test func accountNamesAreUnambiguousAndBalancesLockCurrency() throws {
    let session = try LedgerSession(store: MemoryStore())
    try session.saveAccount(Account(name: "Bank", kind: .bank, openingBalance: 200))
    #expect(throws: LedgerError.self) { try session.saveAccount(Account(name: "  bank  ", kind: .wallet)) }
    #expect(throws: LedgerError.currencyLocked) { try session.changeCurrency("MYR") }
    #expect(session.ledger.accounts.count == 1)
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
