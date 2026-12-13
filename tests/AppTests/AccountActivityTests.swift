import Domain
import Foundation
import Testing
@testable import BroFinance

@Test func settledChargeAndReceiptsLinkToTheOriginalPurchase() {
    let card = Account(name: "Card", kind: .creditCard, openingBalance: -500)
    let bank = Account(name: "Bank", kind: .bank)
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    let friend = Share(name: "Zoë", amount: 7_500)
    let first = Repayment(shareID: friend.id, accountID: bank.id, amount: 5_000,
                          date: date.addingTimeInterval(60))
    let last = Repayment(shareID: friend.id, accountID: card.id, amount: 2_500,
                         date: date.addingTimeInterval(120))
    let dinner = Purchase(title: "Dinner", category: "Food", accountID: card.id, total: 10_000,
                          date: date, shares: [friend], repayments: [first, last])
    let other = Purchase(title: "Dinner", category: "Food", accountID: bank.id, total: 100, date: date)
    let ledger = Ledger(accounts: [card, bank], purchases: [other, dinner])
    let charges = AccountActivity.history(for: card.id, in: ledger)
    let deposits = AccountActivity.history(for: bank.id, in: ledger)
    #expect(charges.map(\.amount) == [2_500, -10_000])
    #expect(charges.map(\.purchaseID) == [dinner.id, dinner.id])
    #expect(deposits.map(\.amount) == [5_000, -100])
    #expect(deposits.map(\.purchaseID) == [dinner.id, other.id])
    #expect(deposits.first?.date == first.date)
    #expect(deposits.first?.subtitle.contains("Received from Zoë") == true)
    #expect(AccountActivity.history(for: card.id, in: ledger, search: "paid").map(\.amount) == [-10_000])
    for query in ["  zoë ", "RECEIVED", "repayment"] {
        let results = AccountActivity.history(for: bank.id, in: ledger, search: query)
        #expect(results.map(\.purchaseID) == [dinner.id])
    }
    for query in ["food", "dinner", date.formatted(date: .abbreviated, time: .omitted)] {
        #expect(AccountActivity.history(for: card.id, in: ledger, search: query).count == 2)
    }
    let summary = AccountSummary(ledger)
    #expect(summary.debt == 8_000)
    #expect(summary.net == -3_100)
    #expect(summary.balances.map(\.displayAmount) == [8_000, 4_900])
}

@Test func cardCreditDoesNotHideDebtOnAnotherCard() {
    let card = Account(name: "Card", kind: .creditCard)
    let second = Account(name: "Travel", kind: .creditCard, openingBalance: -900)
    let friend = Share(name: "Ash", amount: 400)
    let receipt = Repayment(shareID: friend.id, accountID: card.id, amount: 400, date: .now)
    let purchase = Purchase(title: "Coffee", category: "Food", accountID: second.id,
                            total: 800, date: receipt.date, shares: [friend], repayments: [receipt])
    let summary = AccountSummary(Ledger(accounts: [card, second], purchases: [purchase]))
    #expect(summary.net == -1_300)
    #expect(summary.debt == 1_700)
    #expect(summary.balances.first?.label == "Card credit")
    #expect(summary.balances.first?.displayAmount == 400)
}

@Test func openingBalancesRoundTripWithoutChangingIdentity() {
    for kind in AccountKind.allCases {
        var draft = AccountDraft(nil)
        draft.account.name = "  Work  "
        draft.account.kind = kind
        #expect(draft.result?.openingBalance == 0)
        draft.opening = "12.34"
        #expect(draft.result?.openingBalance == (kind == .creditCard ? -1_234 : 1_234))
        let edit = AccountDraft(draft.result)
        #expect(edit.result?.name == "Work")
        #expect(edit.result?.id == draft.account.id)
        #expect(edit.result?.openingBalance == draft.result?.openingBalance)
        draft.opening = "0.001"
        #expect(draft.result == nil)
    }
}
