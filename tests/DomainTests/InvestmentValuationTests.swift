import Domain
import Foundation
import Testing

@Test func investmentValuationAllowedValuesAndProperties() {
    #expect(InvestmentValuation.allowedValues.contains(0))
    #expect(InvestmentValuation.allowedValues.contains(1_000_000_000_000))
    #expect(!InvestmentValuation.allowedValues.contains(-1))
    #expect(!InvestmentValuation.allowedValues.contains(1_000_000_000_001))

    let accountID = UUID()
    let date = Date(timeIntervalSince1970: 1_750_000_000)
    let valuation = InvestmentValuation(
        accountID: accountID,
        valueCents: 123_456,
        date: date,
        note: "Quarter close",
        createdAt: date
    )
    #expect(valuation.accountID == accountID)
    #expect(valuation.valueCents == 123_456)
    #expect(valuation.date == date)
    #expect(valuation.note == "Quarter close")
    #expect(valuation.createdAt == date)
}

@Test func ledgerHasActivityAndCashFlowBalanceWithInvestmentValuations() {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 50_000)
    let idleFund = Account(name: "Idle Fund", kind: .investment, openingBalance: 20_000)
    let now = Date(timeIntervalSince1970: 1_750_000_000)

    let transfer = Purchase(
        kind: .transfer,
        title: "Deposit",
        category: "Transfer",
        accountID: bank.id,
        destinationAccountID: fund.id,
        total: 25_000,
        date: now
    )
    let valuation = InvestmentValuation(
        accountID: fund.id,
        valueCents: 90_000,
        date: now.addingTimeInterval(60),
        note: "Gain",
        createdAt: now
    )
    let valuationOnlyFund = Account(name: "ValOnly", kind: .investment, openingBalance: 10_000)
    let valOnly = InvestmentValuation(
        accountID: valuationOnlyFund.id,
        valueCents: 12_000,
        date: now,
        createdAt: now
    )

    let ledger = Ledger(
        accounts: [bank, fund, idleFund, valuationOnlyFund],
        purchases: [transfer],
        investmentValuations: [valuation, valOnly]
    )

    #expect(ledger.hasInvestmentValuations(for: fund.id) == true)
    #expect(ledger.hasInvestmentValuations(for: valuationOnlyFund.id) == true)
    #expect(ledger.hasInvestmentValuations(for: idleFund.id) == false)
    #expect(ledger.hasInvestmentValuations(for: bank.id) == false)

    // Investment valuation alone counts as activity (locks currency)
    #expect(ledger.hasActivity(for: valuationOnlyFund.id) == true)
    #expect(ledger.hasActivity(for: idleFund.id) == false)

    // cashFlowBalance includes opening + cash flows only (excludes valuation gain)
    #expect(ledger.cashFlowBalance(for: bank.id) == 75_000)
    #expect(ledger.cashFlowBalance(for: fund.id) == 75_000)
    #expect(ledger.cashFlowBalance(for: valuationOnlyFund.id) == 10_000)
    #expect(ledger.cashFlowBalance(for: UUID()) == 0)
}

@Test func ledgerInvestmentValuationsJSONRoundTripAndLegacyDecodeDefault() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let fund = Account(name: "Fund", kind: .investment, openingBalance: 50_000)
    let now = Date(timeIntervalSince1970: 1_750_000_000)
    let valuation = InvestmentValuation(
        accountID: fund.id,
        valueCents: 80_000,
        date: now,
        note: "Statement",
        createdAt: now
    )
    let ledger = Ledger(accounts: [bank, fund], investmentValuations: [valuation])

    let encoded = try JSONEncoder().encode(ledger)
    let decoded = try JSONDecoder().decode(Ledger.self, from: encoded)
    #expect(decoded == ledger)
    #expect(decoded.investmentValuations == [valuation])

    // Decoding v1 JSON missing investmentValuations defaults cleanly to []
    var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    object.removeValue(forKey: "investmentValuations")
    let legacyData = try JSONSerialization.data(withJSONObject: object)
    let legacyDecoded = try JSONDecoder().decode(Ledger.self, from: legacyData)
    #expect(legacyDecoded.investmentValuations.isEmpty)
    #expect(legacyDecoded.accounts == ledger.accounts)
}
