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
    edited.splitMethod = .custom
    #expect(throws: LedgerError.linkedPayments(friends: ["A"])) { try session.savePurchase(edited) }
    edited = paid
    edited.shares[0].amount = 600
    #expect(throws: LedgerError.self) { try session.savePurchase(edited) }
    edited = paid
    edited.total = 1200
    #expect(throws: LedgerError.self) { try session.savePurchase(edited) }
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
        f.payment(401), f.payment(0), f.payment(-1), f.payment(.max),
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
    #expect(throws: LedgerError.overpayment) { try session.record(f.payment(376), for: f.bill.id) }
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
    #expect(ledger.spent(in: january, calendar: utc) == 2_500)
    #expect(ledger.spent(in: january, calendar: malaysia) == 0)
    let month = ledger.summary(in: february, calendar: malaysia)
    #expect(month.spent == 2_500)
    #expect(month.paid == 10_000)
    #expect(month.purchases == [bill])
}

@Test func accountNamesAreUnambiguousAndBalancesLockCurrency() throws {
    let session = try LedgerSession(store: MemoryStore())
    try session.saveAccount(Account(name: "Bank", kind: .bank, openingBalance: 200))
    #expect(throws: LedgerError.self) { try session.saveAccount(Account(name: "  bank  ", kind: .wallet)) }
    #expect(throws: LedgerError.currencyLocked) { try session.changeCurrency("MYR") }
    #expect(session.ledger.accounts.count == 1)
}
