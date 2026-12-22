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
        #expect(draft.result?.openingBalance == (kind.isLiability ? -1_234 : 1_234))
        let edit = AccountDraft(draft.result)
        #expect(edit.result?.name == "Work")
        #expect(edit.result?.id == draft.account.id)
        #expect(edit.result?.openingBalance == draft.result?.openingBalance)
        draft.opening = "0.001"
        #expect(draft.result == nil)
    }
}

@Test func incomeTransferAndSubcategoryActivityAndSearch() {
    let bank = Account(name: "Bank", kind: .bank)
    let savings = Account(name: "Savings", kind: .wallet)
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    let bus = Purchase(kind: .expense, title: "Morning ride", category: "Transportation/Bus",
                       accountID: bank.id, total: 350, date: date)
    let salary = Purchase(kind: .income, title: "Payroll", category: "Salary",
                          accountID: bank.id, total: 250_000, date: date.addingTimeInterval(60))
    let transfer = Purchase(kind: .transfer, title: "Emergency fund", category: "Transfer",
                            accountID: bank.id, destinationAccountID: savings.id,
                            total: 50_000, date: date.addingTimeInterval(120))
    let ledger = Ledger(accounts: [bank, savings], purchases: [bus, salary, transfer])

    let bankHistory = AccountActivity.history(for: bank.id, in: ledger)
    #expect(bankHistory.map(\.amount) == [-50_000, 250_000, -350])
    #expect(bankHistory[0].id == .transferOut(transfer.id))
    #expect(bankHistory[0].description == "Transfer to Savings")
    #expect(bankHistory[1].id == .income(salary.id))
    #expect(bankHistory[1].description == "Received")
    #expect(bankHistory[2].id == .charge(bus.id))

    let savingsHistory = AccountActivity.history(for: savings.id, in: ledger)
    #expect(savingsHistory.count == 1)
    #expect(savingsHistory[0].id == .transferIn(transfer.id))
    #expect(savingsHistory[0].amount == 50_000)
    #expect(savingsHistory[0].description == "Transfer from Bank")
    #expect(savingsHistory[0].id != bankHistory[0].id)

    // Search by kind
    #expect(AccountActivity.history(for: bank.id, in: ledger, search: "income").map(\.purchaseID) == [salary.id])
    #expect(AccountActivity.history(for: bank.id, in: ledger, search: "transfer").map(\.purchaseID) == [transfer.id])
    #expect(AccountActivity.history(for: savings.id, in: ledger, search: "transfer").map(\.purchaseID) == [transfer.id])
    #expect(AccountActivity.history(for: bank.id, in: ledger, search: "expense").map(\.purchaseID) == [bus.id])
    #expect(AccountActivity.history(for: bank.id, in: ledger, search: "charge").map(\.purchaseID) == [bus.id])

    // Search by account names across both sides of transfer
    #expect(AccountActivity.history(for: bank.id, in: ledger, search: "Savings").map(\.purchaseID) == [transfer.id])
    #expect(AccountActivity.history(for: savings.id, in: ledger, search: "Bank").map(\.purchaseID) == [transfer.id])

    // Search by hierarchical category and subcategory
    for query in ["Transportation/Bus", "Transportation", "Bus", "transportation bus"] {
        #expect(AccountActivity.history(for: bank.id, in: ledger, search: query).map(\.purchaseID) == [bus.id])
    }
}

@Test func multiCurrencyAccountSummaryAndCrossCurrencyTransferActivity() {
    let myrBank = Account(name: "MYR Bank", kind: .bank, openingBalance: 50_000, currencyCode: "MYR")
    let sgdWallet = Account(name: "SGD Wallet", kind: .wallet, openingBalance: 0, currencyCode: "SGD")
    let sgdCard = Account(name: "SGD Card", kind: .creditCard, openingBalance: -2_000, currencyCode: "SGD")
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    let transfer = Purchase(
        kind: .transfer, title: "SG trip fund", category: "Transfer",
        accountID: myrBank.id, destinationAccountID: sgdWallet.id,
        total: 35_000, date: date, exchangeRate: 3.50, destinationTotal: 10_000
    )
    let ledger = Ledger(
        accounts: [myrBank, sgdWallet, sgdCard],
        purchases: [transfer],
        currencyCode: "MYR",
        exchangeRates: ["SGD": 3.50]
    )

    let summary = AccountSummary(ledger)
    // MYR Bank: 50_000 - 35_000 = 15_000 MYR
    // SGD Wallet: +10_000 SGD -> 35_000 MYR
    // SGD Card: -2_000 SGD -> -7_000 MYR (debt: 7_000 MYR)
    #expect(summary.net == 43_000)
    #expect(summary.debt == 7_000)

    #expect(summary.balances[0].currencyCode == "MYR")
    #expect(summary.balances[0].isForeign == false)
    #expect(summary.balances[0].balance == 15_000)
    #expect(summary.balances[0].baseBalance == 15_000)

    #expect(summary.balances[1].currencyCode == "SGD")
    #expect(summary.balances[1].isForeign == true)
    #expect(summary.balances[1].balance == 10_000)
    #expect(summary.balances[1].baseBalance == 35_000)

    #expect(summary.balances[2].currencyCode == "SGD")
    #expect(summary.balances[2].isForeign == true)
    #expect(summary.balances[2].owed == 2_000)
    #expect(summary.balances[2].displayAmount == 2_000)
    #expect(summary.balances[2].baseBalance == -7_000)
    #expect(summary.balances[2].baseOwed == 7_000)

    let bankHistory = AccountActivity.history(for: myrBank.id, in: ledger)
    #expect(bankHistory.count == 1)
    #expect(bankHistory[0].amount == -35_000)
    #expect(bankHistory[0].currencyCode == "MYR")

    let walletHistory = AccountActivity.history(for: sgdWallet.id, in: ledger)
    #expect(walletHistory.count == 1)
    #expect(walletHistory[0].amount == 10_000)
    #expect(walletHistory[0].currencyCode == "SGD")
}

@Test func accountDraftCurrencyAndRateFormatting() {
    var draft = AccountDraft(nil, defaultCurrency: "MYR")
    #expect(draft.account.currencyCode == "MYR")
    draft.account.name = "Wise"
    draft.account.currencyCode = "SGD"
    draft.opening = "250.00"
    let saved = draft.result
    #expect(saved?.currencyCode == "SGD")
    #expect(saved?.openingBalance == 25_000)

    let edit = AccountDraft(saved)
    #expect(edit.account.currencyCode == "SGD")

    let us = Locale(identifier: "en_US")
    #expect(RateFormat.parse("3.54", locale: us) == 3.54)
    #expect(RateFormat.parse(" 0.0065 ", locale: us) == 0.0065)
    #expect(RateFormat.parse("0", locale: us) == nil)
    #expect(RateFormat.parse("-2.5", locale: us) == nil)
    #expect(RateFormat.parse("abc", locale: us) == nil)
    #expect(RateFormat.display(3.54, locale: us) == "3.54")
    #expect(RateFormat.display(3573.25, locale: us) == "3573.25")
}

@Test func crossCurrencyRepaymentActivityUsesCreditedAmountAndSummaryExcludesSoftDeletedAccounts() {
    let sgdCard = Account(name: "SGD Card", kind: .creditCard, currencyCode: "SGD", isDeleted: true)
    let myrBank = Account(name: "MYR Bank", kind: .bank, openingBalance: 10_000, currencyCode: "MYR")
    let date = Date(timeIntervalSince1970: 1_700_000_000)

    let friend = Share(name: "Jun", amount: 2_000) // S$20.00
    let receipt = Repayment(
        shareID: friend.id, accountID: myrBank.id, amount: 2_000,
        date: date.addingTimeInterval(60), creditedAmount: 7_000, exchangeRate: 3.50
    )
    let dinner = Purchase(
        title: "Ramen", category: "Food", accountID: sgdCard.id,
        total: 4_000, date: date, shares: [friend], repayments: [receipt]
    )
    let transfer = Purchase(
        kind: .transfer, title: "Pay old card", category: "Transfer",
        accountID: myrBank.id, destinationAccountID: sgdCard.id,
        total: 3_500, date: date.addingTimeInterval(120), exchangeRate: 3.50, destinationTotal: 1_000
    )
    let ledger = Ledger(
        accounts: [sgdCard, myrBank],
        purchases: [dinner, transfer],
        currencyCode: "MYR",
        exchangeRates: ["SGD": 3.50]
    )

    // Active summary excludes soft-deleted SGD Card from balances, net, and debt
    let summary = AccountSummary(ledger)
    #expect(summary.balances.map(\.id) == [myrBank.id])
    #expect(summary.net == 13_500) // 10_000 + 7_000 repayment - 3_500 transfer
    #expect(summary.debt == 0)

    // Activity on MYR Bank uses creditedAmount (7_000 MYR) and resolves deleted account's name on transfer
    let history = AccountActivity.history(for: myrBank.id, in: ledger)
    #expect(history.count == 2)
    #expect(history[0].id == .transferOut(transfer.id))
    #expect(history[0].description == "Transfer to SGD Card")
    #expect(history[1].id == .repayment(receipt.id))
    #expect(history[1].amount == 7_000)
    #expect(history[1].currencyCode == "MYR")
}

@Test func netWorthIncludesArchivedAssetsAndDebtWhileAvailableIncludesOnlyLiquidBalances() {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 10_000)
    let savings = Account(name: "Savings", kind: .savings, openingBalance: 2_000,
                          currencyCode: "EUR", isArchived: true)
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 4_000, currencyCode: "EUR")
    let loan = Account(name: "Loan", kind: .loan, openingBalance: -1_000,
                       currencyCode: "EUR", isArchived: true)
    let card = Account(name: "Card", kind: .creditCard, openingBalance: -500)
    let credit = Account(name: "Overpaid", kind: .loan, openingBalance: 200)
    let removed = Account(name: "Old", kind: .cash, openingBalance: 9_000, isDeleted: true)
    let summary = AccountSummary(Ledger(accounts: [bank, savings, fund, loan, card, credit, removed],
                                        exchangeRates: ["EUR": 1.5]))
    #expect(summary.balances.map(\.account) == [bank, fund, card, credit])
    #expect(summary.archivedBalances.map(\.account) == [savings, loan])
    #expect(summary.available == 13_000)
    #expect(summary.debt == 2_000)
    #expect(summary.net == 17_200)
    #expect(summary.archivedBalances.last?.label == "Amount owed")
    #expect(summary.archivedBalances.last?.displayAmount == 1_000)
    #expect(summary.balances.last?.label == "Credit")
    #expect(summary.balances.last?.owed == 0)
    #expect(summary.standardBalances.map(\.account) == [bank, card, credit])
    #expect(summary.investmentBalances.map(\.account) == [fund])
}

@Test func accountSummaryNetWorthIncludesInvestmentValuationGainsWhileAvailableStaysLiquid() {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 10_000)
    let fund = Account(name: "VOO", kind: .investment, openingBalance: 50_000)
    let now = Date(timeIntervalSince1970: 1_750_000_000)
    let val = InvestmentValuation(accountID: fund.id, valueCents: 65_000, date: now, createdAt: now)
    let summary = AccountSummary(Ledger(accounts: [bank, fund], investmentValuations: [val]))

    #expect(summary.standardBalances.map(\.account) == [bank])
    #expect(summary.investmentBalances.map(\.account) == [fund])
    #expect(summary.investmentBalances.first?.balance == 65_000)
    #expect(summary.available == 10_000)
    #expect(summary.net == 75_000)
}

@Test func accountDraftOpenedAtDefaultsToNilAndRoundTripsWhenEnabled() {
    var fresh = AccountDraft(nil)
    fresh.account.name = "Checking"
    #expect(fresh.hasOpenedAt == false)
    #expect(fresh.result?.openedAt == nil)

    let opened = Date(timeIntervalSince1970: 1_735_689_600)
    fresh.hasOpenedAt = true
    fresh.openedAt = opened
    let saved = fresh.result
    #expect(saved?.openedAt == opened)

    var edit = AccountDraft(saved)
    #expect(edit.hasOpenedAt == true)
    #expect(edit.openedAt == opened)
    edit.hasOpenedAt = false
    #expect(edit.result?.openedAt == nil)
}

@Test func balanceHistoryFinalPointMatchesAccountSummaryExactly() {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 50_000, currencyCode: "MYR")
    let sgdWallet = Account(name: "SGD Wallet", kind: .wallet, openingBalance: 10_000, currencyCode: "SGD")
    let card = Account(name: "Card", kind: .creditCard, openingBalance: -3_000, currencyCode: "MYR")
    let fund = Account(name: "VOO", kind: .investment, openingBalance: 20_000, currencyCode: "SGD")
    let archived = Account(name: "Old Savings", kind: .savings, openingBalance: 5_000, currencyCode: "MYR", isArchived: true)
    let deleted = Account(name: "Deleted", kind: .cash, openingBalance: 99_000, currencyCode: "MYR", isDeleted: true)

    let now = Date(timeIntervalSince1970: 1_765_800_000)
    let valuation = InvestmentValuation(accountID: fund.id, valueCents: 24_000, date: now.addingTimeInterval(-86_400), createdAt: now)
    let goal = SavingsGoal(
        name: "Trip",
        currencyCode: "SGD",
        targetCents: 15_000,
        allocations: [GoalAllocation(accountID: sgdWallet.id, reservedCents: 3_333)],
        events: [GoalEvent(kind: .topUp, accountID: sgdWallet.id, amount: 3_333, date: now.addingTimeInterval(-3_600))]
    )

    let ledger = Ledger(
        accounts: [bank, sgdWallet, card, fund, archived, deleted],
        currencyCode: "MYR",
        exchangeRates: ["SGD": 3.333],
        savingsGoals: [goal],
        investmentValuations: [valuation]
    )

    let summary = AccountSummary(ledger)
    let series = ledger.balanceHistory(accountID: nil, granularity: .month, asOf: now)
    let last = series.points.last

    #expect(series.isMultiCurrencyCombined == true)
    #expect(last?.primaryValue == summary.net)
    #expect(last?.availableValue == summary.available)
    #expect(last?.secondaryValue == summary.debt)
}

@Test func loanBalanceAdjustmentsAppearInAccountActivityAndSearch() {
    let loan = Account(name: "Mortgage", kind: .loan, openingBalance: -10_000_000, currencyCode: "MYR")
    let syncDate = Date(timeIntervalSince1970: 1_766_000_000)
    let adj = BalanceAdjustment(accountID: loan.id, date: syncDate, deltaCents: 25_000, reason: .loanSync, note: "Bank statement")
    let ledger = Ledger(accounts: [loan], currencyCode: "MYR", balanceAdjustments: [adj])

    let entries = AccountActivity.history(for: loan.id, in: ledger)
    #expect(entries.count == 1)
    #expect(entries[0].id == .adjustment(adj.id))
    #expect(entries[0].isAdjustment == true)
    #expect(entries[0].purchaseID == nil)
    #expect(entries[0].amount == 25_000)
    #expect(entries[0].description == "Bank statement")
    #expect(AccountActivity.history(for: loan.id, in: ledger, search: "adjustment").count == 1)
    #expect(AccountActivity.history(for: loan.id, in: ledger, search: "sync").count == 1)
}
