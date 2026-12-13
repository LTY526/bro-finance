import Foundation
import Testing
@testable import BroFinance

@Test func decimalInputPreservesEveryCent() {
    let us = Locale(identifier: "en_US")
    #expect(MoneyInput.parse(" 100 ", locale: us) == 10_000)
    #expect(MoneyInput.parse(".5", locale: us) == 50)
    #expect(MoneyInput.parse("6.67", locale: us) == 667)
    #expect(MoneyInput.parse("0", locale: us) == 0)
    for text in ["", " ", ".", "-1", "1.111", "$1.00", "1,000", "1e4", "5.0.1", "²", "92233720368547759"] {
        #expect(MoneyInput.parse(text, locale: us) == nil)
    }
    #expect(MoneyInput.display(2_500, currency: "USD", locale: us) == "$25.00")
    #expect(MoneyInput.edit(123_456, locale: us) == "1234.56")
}

@Test func localizedMoneyRoundTrips() {
    for identifier in ["en_MY", "de_DE", "ar_EG", "fr_FR"] {
        let locale = Locale(identifier: identifier)
        for cents: Int64 in [0, 1, 10, 3_450, 99_999_999_999] {
            let text = MoneyInput.edit(cents, locale: locale)
            #expect(MoneyInput.parse(text, locale: locale) == cents)
        }
    }
}
