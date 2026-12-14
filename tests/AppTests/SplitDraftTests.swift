import Domain
import Foundation
import Testing
@testable import BroFinance

struct SplitDraftTests {
    private let bill = Purchase(
        title: "Dinner", category: "Food", accountID: UUID(), total: 10_000, date: .now
    )

    private func split(_ names: [String]) -> SplitDraft {
        var draft = SplitDraft(purchase: bill)
        for name in names {
            draft.pendingName = name
            draft.add()
        }
        return draft
    }

    @Test func addingFriendsUpdatesOneCharge() throws {
        var draft = split([])
        let ordinary = try draft.applying(to: bill)
        #expect(ordinary.personalShare == 10_000)
        #expect(ordinary.outstanding == 0)

        draft = split(["A", "B", "C"])
        let four = try draft.applying(to: ordinary)
        #expect(four.id == ordinary.id)
        #expect(four.personalShare == 2_500)
        #expect(four.outstanding == 7_500)
        #expect(four.shares.map(\.amount) == [2_500, 2_500, 2_500])

        draft.pendingName = "D"
        draft.add()
        let five = try draft.applying(to: four)
        #expect(five.personalShare == 2_000)
        #expect(five.shares.map(\.amount) == [2_000, 2_000, 2_000, 2_000])
        #expect(five.shares.prefix(3).map(\.id) == four.shares.map(\.id))
    }

    @Test func roundsInDisplayOrderAndRecalculatesAfterEditingTotal() throws {
        var charge = bill
        charge.total = 2_000
        let three = try split(["A", "B"]).applying(to: charge)
        #expect(three.personalShare == 667)
        #expect(three.shares.map(\.amount) == [667, 666])
        let reopened = SplitDraft(purchase: three)
        charge.total = 2_100
        let changed = try reopened.applying(to: charge)
        #expect(changed.shares.map(\.amount) == [700, 700])
        charge.total = 2
        #expect(throws: (any Error).self) { try reopened.applying(to: charge) }
    }

    @Test func customSharesLeaveTheRemainderAndSurviveCancel() throws {
        var draft = split(["A", "B"])
        draft.select(.custom, total: bill.total)
        draft.friends[0].amount = "60"
        draft.friends[1].amount = "15.50"
        let saved = try draft.applying(to: bill)
        #expect(saved.personalShare == 2_450)
        #expect(saved.outstanding == 7_550)
        let original = SplitDraft(purchase: saved)
        var scratch = original
        scratch.friends.removeFirst()
        let reduced = try scratch.applying(to: saved)
        #expect(reduced.outstanding == 1_550)
        #expect(reduced.shares.first?.id == saved.shares.last?.id)
        scratch.friends.removeAll()
        let removed = try scratch.applying(to: saved)
        #expect(removed.personalShare == 10_000)
        #expect(removed.shares.isEmpty)
        let unchanged = try original.applying(to: saved)
        #expect(unchanged == saved)
    }

    @Test func switchingModesPreservesCustomAmounts() throws {
        var draft = split(["A"])
        draft.select(.custom, total: bill.total)
        draft.friends[0].amount = "31.50"
        draft.select(.equal, total: bill.total)
        let equal = try draft.applying(to: bill)
        #expect(equal.personalShare == 5_000)
        draft.select(.custom, total: bill.total)
        let custom = try draft.applying(to: bill)
        #expect(custom.personalShare == 6_850)
        #expect(custom.shares.first?.id == equal.shares.first?.id)
    }

    @Test func aCustomShareThatLooksEqualStaysFixedAfterReopening() throws {
        var draft = split(["A"])
        draft.select(.custom, total: bill.total)
        let saved = try draft.applying(to: bill)
        let data = try JSONEncoder().encode(saved)
        var edited = try JSONDecoder().decode(Purchase.self, from: data)
        let reopened = SplitDraft(purchase: edited)
        edited.total = 12_000
        let result = try reopened.applying(to: edited)
        #expect(reopened.mode == .custom)
        #expect(result.shares.first?.amount == 5_000)
        #expect(result.personalShare == 7_000)
    }

    @Test func customAmountsMustBeCompleteAndCoveredByTheBill() throws {
        var draft = split(["A", "B"])
        draft.select(.custom, total: bill.total)
        draft.friends[0].amount = "70"
        for input in ["", ".", "0", "-1", "3.456", "30.01", "999999999999999999999"] {
            draft.friends[1].amount = input
            #expect(throws: (any Error).self) { try draft.applying(to: bill) }
        }
        draft.friends[1].amount = "30"
        let covered = try draft.applying(to: bill)
        #expect(covered.personalShare == 0)
    }

    @Test func pendingAndDuplicateNamesCannotBeSilentlyDropped() throws {
        var draft = split([" A "])
        for name in ["a", " A ", "You", " YOU "] {
            draft.pendingName = name
            draft.add()
            #expect(throws: (any Error).self) { try draft.applying(to: bill) }
        }
        draft.pendingName = "B"
        #expect(throws: (any Error).self) { try draft.applying(to: bill) }
        draft.add()
        let result = try draft.applying(to: bill)
        #expect(result.shares.map(\.name) == ["A", "B"])
    }

    @Test func paidBillAllowsSplitEditsWhenRepaidFriendsRemain() throws {
        let share = Share(name: "A", amount: 5_000, isSettled: true)
        let payment = Repayment(shareID: share.id, accountID: bill.accountID, amount: 1_000, date: .now)
        let paid = Purchase(title: bill.title, category: bill.category, accountID: bill.accountID,
                            total: bill.total, date: bill.date, shares: [share],
                            splitMethod: .custom, repayments: [payment])

        #expect(throws: (any Error).self) { try split(["B"]).applying(to: paid) }

        var draft = SplitDraft(purchase: paid)
        draft.friends[0].amount = "40"
        draft.pendingName = "B"
        draft.add()
        draft.friends[1].amount = "25"

        let updated = try draft.applying(to: paid)
        #expect(updated.shares.count == 2)
        #expect(updated.shares[0].id == share.id)
        #expect(updated.shares[0].amount == 4_000)
        #expect(updated.shares[0].isSettled == true)
        #expect(updated.shares[1].name == "B")
        #expect(updated.shares[1].amount == 2_500)
        #expect(updated.shares[1].isSettled == false)
        #expect(updated.repayments == [payment])
        #expect(updated.outstanding == 2_500)
    }
}
