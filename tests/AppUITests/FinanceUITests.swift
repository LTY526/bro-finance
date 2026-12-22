import XCTest

@MainActor
final class FinanceUITests: XCTestCase {
    private let app = XCUIApplication()

    private func launch() {
        continueAfterFailure = false
        app.launchEnvironment["BRO_FINANCE_TEST_LEDGER"] = UUID().uuidString
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    func testHideBalancesAndClearTransactions() {
        launch()
        startDinner()
        app.buttons["expense.save"].tap()
        let spent = app.staticTexts["home.spent"]
        let toggle = app.buttons["home.privacyToggle"]
        let row = app.buttons["home.expense.0"]
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        XCTAssertTrue(row.label.contains("-$100.00"), row.label)
        XCTAssertEqual(spent.label, "$100.00")
        toggle.tap()
        // VoiceOver replaces the visible •••• mask with a spoken label.
        XCTAssertTrue(spent.wait(for: \.label, toEqual: "Hidden amount", timeout: 3))
        XCTAssertTrue(row.label.contains("Hidden amount"))
        XCTAssertFalse(row.label.contains("100.00"))
        toggle.tap()
        XCTAssertTrue(spent.wait(for: \.label, toEqual: "$100.00", timeout: 3))

        app.tabBars.buttons["Settings"].tap()
        let clear = app.buttons["settings.clearTransactions"]
        reveal(clear)
        clear.tap()
        app.alerts.buttons["settings.clearTransactionsConfirm"].firstMatch.tap()
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["No transactions this month"].waitForExistence(timeout: 3))
        XCTAssertEqual(spent.label, "$0.00")
        XCTAssertFalse(row.exists)
        app.tabBars.buttons["Accounts"].tap()
        for name in ["Cash", "Bank", "Wallet", "Card"] {
            let accountButton = app.buttons["accounts.\(name)"]
            reveal(accountButton)
            XCTAssertTrue(accountButton.waitForExistence(timeout: 3))
        }
        XCTAssertTrue(app.buttons["accounts.Card"].label.contains("$0.00"))
    }

    func testBudgetsAndCategoryInsightsDrillDown() {
        launch()
        let insights = app.tabBars.buttons["Insights"]
        XCTAssertTrue(insights.waitForExistence(timeout: 6))
        insights.tap()
        app.buttons["insights.addBudget"].tap()
        choose("budget.scope", "Food")
        calcAmount("budget.limit", "10000")
        app.buttons["budget.save"].tap()
        let budget = app.buttons["insights.budget.Food"]
        XCTAssertTrue(budget.waitForExistence(timeout: 3))
        XCTAssertTrue(budget.label.contains("$0.00"))

        app.tabBars.buttons["Home"].tap()
        app.buttons["home.add"].tap()
        enterDigits("7500")
        app.buttons["calc.key.ok"].tap()
        app.buttons["tray.account.Card"].tap()
        app.buttons["tray.category.Food"].tap()
        app.buttons["tray.subcategory.Dinner"].tap()
        app.buttons["expense.save"].tap()
        XCTAssertTrue(app.buttons["home.expense.0"].waitForExistence(timeout: 3))
        insights.tap()
        XCTAssertTrue(budget.waitForExistence(timeout: 3))
        for text in ["$75.00", "$100.00", "70%+"] {
            XCTAssertTrue(budget.label.contains(text), budget.label)
        }
        let privacy = app.buttons["insights.privacyToggle"]
        privacy.tap()
        XCTAssertTrue(budget.label.contains("Hidden amount"))
        XCTAssertFalse(budget.label.contains("$"))
        privacy.tap()

        let food = app.buttons["insights.category.Food"]
        for _ in 0..<3 where !food.isHittable { app.swipeUp() }
        XCTAssertTrue(food.label.contains("$75.00"))
        food.tap()
        let dinner = app.buttons["insights.subcategory.Food/Dinner"]
        XCTAssertTrue(dinner.waitForExistence(timeout: 3))
        if !dinner.isHittable { app.swipeUp() }
        dinner.tap()
        let purchase = app.buttons["insights.purchase.0"]
        XCTAssertTrue(purchase.waitForExistence(timeout: 3))
        XCTAssertTrue(purchase.label.contains("Dinner"))
        purchase.tap()
        XCTAssertTrue(app.buttons["detail.edit"].waitForExistence(timeout: 3))
    }

    func testGlobalSearchTagsAndCalendarView() {
        launch()
        startDinner()
        app.buttons["expense.tags.toggle"].tap()
        XCTAssertTrue(app.textFields["expense.tags.input"].waitForExistence(timeout: 3))
        field("expense.tags.input", "trip")
        app.buttons["expense.save"].tap()
        XCTAssertTrue(app.buttons["home.search"].waitForExistence(timeout: 4))
        app.buttons["home.search"].tap()
        field("search.input", "trip")
        app.buttons["search.kind.income"].tap()
        let result = app.buttons["search.result.0"]
        XCTAssertTrue(result.waitForNonExistence(timeout: 3))
        app.buttons["search.kind.expense"].tap()
        XCTAssertTrue(result.waitForExistence(timeout: 3))
        XCTAssertTrue(result.label.contains("Dinner"))
        result.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.tags"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.textFields["search.input"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.segmentedControls["home.viewMode"].buttons["Calendar"].tap()
        app.buttons["calendar.today"].tap()
        let dinner = app.buttons["home.expense.0"]
        XCTAssertTrue(dinner.waitForExistence(timeout: 3))
        XCTAssertTrue(dinner.label.contains("Dinner"))
        dinner.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.tags"].waitForExistence(timeout: 3))
    }

    func testEmptyLedgerAndNavigation() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.income"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "$0.00")
        app.buttons["home.add"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["expense.kind"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["calc.key.1"].waitForExistence(timeout: 3))
        app.buttons["tray.field.account"].tap()
        XCTAssertTrue(app.buttons["tray.account.Bank"].waitForExistence(timeout: 3))
        app.buttons["expense.cancel"].tap()
        app.tabBars.buttons["Accounts"].tap()
        XCTAssertTrue(app.buttons["accounts.Card"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["No transactions this month"].exists)
    }

    func testCurrencySettingsNavigation() {
        launch()
        app.tabBars.buttons["Settings"].tap()
        let currencies = app.buttons["settings.currencies"]
        XCTAssertTrue(currencies.waitForExistence(timeout: 3))
        let picker = app.descendants(matching: .any)["settings.baseCurrency"]
        XCTAssertFalse(picker.exists)
        currencies.tap()
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        let sgdRate = app.buttons["settings.rate.SGD"]
        reveal(sgdRate)
        XCTAssertTrue(sgdRate.waitForExistence(timeout: 3))
    }

    func testSpendingCardAndFloatingAddButtons() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.income"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "$0.00")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Total paid")).count, 0)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Friends")).count, 0)

        let window = app.windows.firstMatch
        let tabBar = app.tabBars.firstMatch
        let homeAdd = app.buttons["home.add"]
        XCTAssertTrue(homeAdd.waitForExistence(timeout: 3))
        XCTAssertEqual(homeAdd.label, "Add transaction")
        XCTAssertFalse(app.navigationBars.buttons["home.add"].exists)
        XCTAssertGreaterThan(homeAdd.frame.midX, window.frame.midX)
        XCTAssertGreaterThan(homeAdd.frame.midY, window.frame.midY)
        XCTAssertLessThanOrEqual(homeAdd.frame.maxY, tabBar.frame.minY + 1)
        attach("Home with floating add button")
        homeAdd.tap()
        XCTAssertTrue(app.buttons["expense.cancel"].waitForExistence(timeout: 3))
        app.buttons["expense.cancel"].tap()

        app.tabBars.buttons["Accounts"].tap()
        XCTAssertTrue(app.buttons["accounts.Card"].waitForExistence(timeout: 3))
        let accountsAdd = app.buttons["accounts.add"]
        XCTAssertTrue(accountsAdd.waitForExistence(timeout: 3))
        XCTAssertEqual(accountsAdd.label, "Add account")
        XCTAssertFalse(app.navigationBars.buttons["accounts.add"].exists)
        XCTAssertGreaterThan(accountsAdd.frame.midX, window.frame.midX)
        XCTAssertGreaterThan(accountsAdd.frame.midY, window.frame.midY)
        XCTAssertLessThanOrEqual(accountsAdd.frame.maxY, tabBar.frame.minY + 1)
        attach("Accounts with floating add button")
        accountsAdd.tap()
        XCTAssertTrue(app.buttons["account.cancel"].waitForExistence(timeout: 3))
        app.buttons["account.cancel"].tap()
    }

    func testSwipeToDeleteFriendInSplitBillSheet() {
        launch()
        startDinner()
        app.buttons["expense.split"].tap()
        let name = app.textFields["split.name"]
        name.tap()
        for friend in ["A", "B"] {
            name.typeText(friend)
            app.buttons["split.add"].tap()
        }
        if app.buttons["keyboard.hide"].exists { app.buttons["keyboard.hide"].tap() }
        XCTAssertTrue(app.staticTexts["You + 2 friends"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Remove A"].waitForExistence(timeout: 3))
        let removeB = app.buttons["Remove B"]
        XCTAssertTrue(removeB.waitForExistence(timeout: 3))

        let friendB = app.staticTexts["B"]
        XCTAssertTrue(friendB.waitForExistence(timeout: 3))
        removeB.tap()
        XCTAssertFalse(app.staticTexts["Remove this friend?"].exists)
        XCTAssertTrue(friendB.waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["You + 1 friend"].waitForExistence(timeout: 3))

        app.buttons["split.done"].tap()
        app.buttons["expense.save"].tap()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$100.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$50.00")
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Total paid")).count, 0)
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", "Friends")).count, 0)
    }
}

extension FinanceUITests {
    private func field(_ id: String, _ text: String, replacing: Bool = false) {
        let input = app.textFields[id]
        if replacing, let current = input.value as? String {
            input.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        } else {
            input.tap()
        }
        input.typeText(text)
        XCTAssertEqual(input.value as? String, text)
    }

    private func choose(_ id: String, _ option: String) {
        app.buttons[id].tap()
        app.buttons[option].tap()
    }

    private func reveal(_ element: XCUIElement, maxSwipes: Int = 6, up: Bool = true) {
        for _ in 0..<maxSwipes where !element.exists || !element.isHittable {
            if up {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
                start.press(forDuration: 0.02, thenDragTo: end)
            } else {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                start.press(forDuration: 0.02, thenDragTo: end)
            }
        }
    }

    private func setToggle(_ toggle: XCUIElement, on: Bool) {
        let expected = on ? "1" : "0"
        XCTAssertTrue(toggle.waitForExistence(timeout: 3))
        if (toggle.value as? String) == expected { return }
        let innerSwitch = toggle.switches.firstMatch
        if innerSwitch.exists {
            innerSwitch.tap()
        } else {
            toggle.tap()
        }
        if (toggle.value as? String) != expected {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertEqual(toggle.value as? String, expected)
    }

    private func attach(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func enterDigits(_ digits: String) {
        for digit in digits {
            app.buttons["calc.key.\(digit)"].tap()
        }
    }

    private func calcAmount(_ id: String, _ centsDigits: String) {
        let button = app.buttons[id]
        reveal(button)
        XCTAssertTrue(button.waitForExistence(timeout: 3))
        button.tap()
        XCTAssertTrue(app.buttons["calc.key.clear"].waitForExistence(timeout: 3))
        app.buttons["calc.key.clear"].tap()
        enterDigits(centsDigits)
        app.buttons["calc.key.ok"].tap()
    }

    private func enterAmount(_ cents: Int, note: String? = nil) {
        app.buttons["tray.field.amount"].tap()
        enterDigits(String(cents))
        if let note {
            field("tray.field.note", note)
            app.buttons["keyboard.done"].tap()
        }
    }

    private func startDinner(cents: Int = 100_00) {
        app.buttons["home.add"].tap()
        app.buttons["tray.field.account"].tap()
        app.buttons["tray.account.Card"].tap()
        enterAmount(cents, note: "Dinner")
    }

    private func splitDinner(friends: [String] = ["A", "B", "C"]) {
        app.buttons["expense.split"].tap()
        let name = app.textFields["split.name"]
        name.tap()
        for friend in friends {
            name.typeText(friend)
            app.buttons["split.add"].tap()
        }
        if app.buttons["keyboard.hide"].exists { app.buttons["keyboard.hide"].tap() }
        XCTAssertTrue(app.staticTexts["You + \(friends.count) friends"].exists)
        attach("Equal split")
        app.buttons["split.done"].tap()
        attach("Dinner preview")
        app.buttons["expense.save"].tap()
    }

    private func enterRepaymentAmount(_ cents: Int) {
        let amountButton = app.buttons["repayment.amount"]
        XCTAssertTrue(amountButton.waitForExistence(timeout: 3))
        if !app.buttons["calc.key.plus"].exists {
            amountButton.tap()
        }
        XCTAssertTrue(app.buttons["calc.key.clear"].waitForExistence(timeout: 3))
        app.buttons["calc.key.clear"].tap()
        if cents > 0 {
            enterDigits(String(cents))
        }
        let expected = "\(cents / 100).\(String(format: "%02d", cents % 100))"
        XCTAssertEqual(amountButton.value as? String, expected)
    }

    private func selectRepaymentAccount(_ account: String) {
        let pill = app.buttons["repayment.account"]
        XCTAssertTrue(pill.waitForExistence(timeout: 3))
        pill.tap()
        let tile = app.buttons["repayment.account.\(account)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 3))
        tile.tap()
    }

    private func savePayment(_ account: String, cents: Int? = nil, twice: Bool = false, expectedSpent: String) {
        app.buttons["home.repay.0"].tap()
        if let cents { enterRepaymentAmount(cents) }
        if account != "Bank" { selectRepaymentAccount(account) }
        if twice {
            app.buttons["repayment.save"].doubleTap()
        } else {
            app.buttons["repayment.save"].tap()
        }
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, expectedSpent)
    }

    func testDinnerRepaymentsAndUndo() {
        launch()
        startDinner()
        splitDinner()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$100.00")
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$100.00"))
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$75.00")
        attach("Home with split dinner")
        savePayment("Bank", twice: true, expectedSpent: "$75.00")
        XCTAssertTrue(app.buttons["home.repayment.0"].waitForExistence(timeout: 3))
        reveal(app.buttons["home.expense.0"])
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$75.00"))
        reveal(app.staticTexts["home.owed"], up: false)
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$50.00")
        savePayment("Wallet", cents: 10_00, expectedSpent: "$65.00")
        reveal(app.buttons["home.expense.0"])
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$65.00"))
        app.terminate()
        app.launch()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$65.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$40.00")
        XCTAssertTrue(app.buttons["home.repay.0"].label.contains("$15.00"))
        attach("Partial repayment after reopening")
        savePayment("Cash", expectedSpent: "$50.00")
        savePayment("Bank", expectedSpent: "$25.00")
        reveal(app.buttons["home.expense.0"])
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$25.00"))
        reveal(app.staticTexts["home.balance"], up: false)
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$25.00")
        XCTAssertFalse(app.staticTexts["home.owed"].exists)
        app.tabBars.buttons["Accounts"].tap()
        attach("Settled accounts")
        for (account, amount) in [("Bank", "$50.00"), ("Wallet", "$10.00"), ("Cash", "$15.00"), ("Card", "$100.00")] {
            XCTAssertTrue(app.buttons["accounts.\(account)"].label.contains(amount))
        }
        app.buttons["accounts.Card"].tap()
        XCTAssertTrue(app.buttons["account.entry.0"].label.contains("Dinner"))
        XCTAssertFalse(app.buttons["account.entry.1"].exists)
        app.buttons["account.entry.0"].tap()
        let auditRow = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "+$25.00", "Bank")
        ).firstMatch
        XCTAssertTrue(auditRow.waitForExistence(timeout: 3))
        for _ in 0..<3 where !app.buttons["detail.delete"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.descendants(matching: .any)["detail.metadataCard"].firstMatch.exists)
        XCTAssertTrue(app.buttons["detail.delete"].exists)
        XCTAssertFalse(app.buttons["detail.delete"].isEnabled)
        XCTAssertTrue(app.buttons["detail.delete"].label.contains("Undo repayments first"))
        let undo3 = app.buttons["detail.undo.3"]
        reveal(undo3, up: false)
        undo3.tap()
        app.alerts.buttons["detail.undoConfirm"].firstMatch.tap()
        XCTAssertTrue(app.buttons["detail.undo.3"].waitForNonExistence(timeout: 3))
        app.tabBars.buttons["Home"].tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$50.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$50.00")
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$50.00"))
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$25.00")
        savePayment("Wallet", expectedSpent: "$25.00")
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$25.00"))
        XCTAssertFalse(app.staticTexts["home.owed"].exists)
        app.tabBars.buttons["Accounts"].tap()
        app.navigationBars.buttons["Card"].tap()
        app.navigationBars.buttons["Accounts"].tap()
        XCTAssertTrue(app.buttons["accounts.Bank"].label.contains("$25.00"))
        XCTAssertTrue(app.buttons["accounts.Wallet"].label.contains("$35.00"))
    }
}

extension FinanceUITests {
    func testSplitExistingExpenseAndCancelDraft() {
        launch()
        startDinner()
        app.buttons["expense.save"].tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        XCTAssertFalse(app.staticTexts["home.owed"].exists)
        app.terminate()
        app.launch()
        app.buttons["home.expense.0"].tap()
        app.buttons["detail.edit"].tap()
        field("tray.field.note", "Supper", replacing: true)
        app.buttons["keyboard.done"].tap()
        app.buttons["expense.split"].tap()
        field("split.name", "Kay")
        app.buttons["split.add"].tap()
        app.buttons["split.cancel"].tap()
        XCTAssertFalse(app.staticTexts["You + 1 friend"].exists)
        splitDinner()
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$100.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$75.00")
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("Supper"))
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$100.00"))
        XCTAssertFalse(app.buttons["home.expense.1"].exists)
        app.tabBars.buttons["Accounts"].tap()
        app.buttons["accounts.Card"].tap()
        XCTAssertTrue(app.buttons["account.entry.0"].label.contains("$100.00"))
        XCTAssertFalse(app.buttons["account.entry.1"].exists)
    }
}

extension FinanceUITests {
    func testCustomSplitAndDelete() {
        launch()
        startDinner()
        app.buttons["expense.split"].tap()
        field("split.name", "Lee")
        app.buttons["split.add"].tap()
        app.descendants(matching: .any)["split.mode"].buttons["Custom"].tap()

        let leeAmount = app.buttons["split.amount.0"]
        XCTAssertTrue(leeAmount.waitForExistence(timeout: 3))
        leeAmount.tap()
        XCTAssertTrue(app.buttons["calc.key.1"].waitForExistence(timeout: 3))

        for key in [
            "calc.key.clear",
            "calc.key.1", "calc.key.0", "calc.key.1", "calc.key.0", "calc.key.0"
        ] {
            app.buttons[key].tap()
        }
        XCTAssertFalse(app.buttons["split.done"].isEnabled)

        for key in [
            "calc.key.clear",
            "calc.key.3", "calc.key.6", "calc.key.7", "calc.key.5",
            "calc.key.ok"
        ] {
            app.buttons[key].tap()
        }
        XCTAssertTrue(app.buttons["split.tray.close"].waitForNonExistence(timeout: 3))
        XCTAssertTrue(app.buttons["split.done"].isEnabled)
        attach("Custom split")
        app.buttons["split.done"].tap()
        app.buttons["expense.save"].tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$100.00")
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$100.00"))
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$36.75")
        app.buttons["home.expense.0"].tap()
        let deleteButton = app.buttons["detail.delete"]
        reveal(deleteButton)
        deleteButton.tap()
        app.alerts.buttons["detail.deleteConfirm"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "$0.00")
        XCTAssertFalse(app.staticTexts["home.owed"].exists)
    }

    func testPreviousMonthFivePeopleAndRepaymentThisMonth() {
        launch()
        app.buttons["home.previous"].tap()
        let previous = app.staticTexts["home.month"].label
        startDinner()
        splitDinner(friends: ["A", "B", "C", "D"])
        XCTAssertEqual(app.staticTexts["home.month"].label, previous)
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$100.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$80.00")
        app.buttons["home.next"].tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.income"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$80.00")
        app.buttons["home.moreShares"].tap()
        app.buttons["home.repay.3"].tap()
        enterRepaymentAmount(0)
        XCTAssertFalse(app.buttons["repayment.save"].isEnabled)
        enterRepaymentAmount(20_00)
        XCTAssertTrue(app.buttons["repayment.save"].isEnabled)
        app.buttons["repayment.save"].tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.income"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$60.00")
        app.buttons["home.previous"].tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$80.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$80.00")
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$80.00"))
        app.buttons["home.expense.0"].tap()
        app.buttons["detail.edit"].tap()
        XCTAssertFalse(app.buttons["tray.field.amount"].isEnabled)
        XCTAssertTrue(app.buttons["expense.split"].isEnabled)
        XCTAssertTrue(app.textFields["tray.field.note"].isEnabled)
    }

    func testPartialSettleReopenAndOverpayment() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))

        // Create a $90 expense split equally among You, A, and B ($30 each)
        startDinner(cents: 90_00)
        splitDinner(friends: ["A", "B"])

        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$90.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$60.00")

        // Record a partial $20 repayment from A with Settle remaining toggled ON
        app.buttons["home.repay.0"].tap()
        enterRepaymentAmount(20_00)
        let settleToggle = app.switches["repayment.settleRemaining"]
        XCTAssertTrue(settleToggle.waitForExistence(timeout: 3))
        if (settleToggle.value as? String) != "1" {
            settleToggle.tap()
        }
        if (settleToggle.value as? String) != "1" {
            settleToggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        }
        XCTAssertEqual(settleToggle.value as? String, "1")
        app.buttons["repayment.save"].tap()

        // Verify A disappears from Owed to you, home.owed drops from $60 to $30, and home.spent is $70.00
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$70.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$30.00")
        XCTAssertTrue(app.buttons["home.repay.0"].label.contains("B"))
        XCTAssertFalse(app.buttons["home.repay.1"].exists)

        // Open purchase detail, verify A shows "Settled", tap inline Reopen, verify "Pending" + "$10.00 remaining"
        app.buttons["home.expense.0"].tap()
        let settledBadge = app.staticTexts["Settled"]
        XCTAssertTrue(settledBadge.waitForExistence(timeout: 3))

        let partialAudit = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "+$20.00", "Bank")
        ).firstMatch
        XCTAssertTrue(partialAudit.waitForExistence(timeout: 3))

        let reopenButton = app.buttons["detail.reopen.0"]
        XCTAssertTrue(reopenButton.waitForExistence(timeout: 3))
        reopenButton.tap()
        XCTAssertTrue(settledBadge.waitForNonExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Pending")).count, 2)
        XCTAssertFalse(app.staticTexts["Unpaid"].exists)
        XCTAssertTrue(app.staticTexts["$10.00 remaining"].waitForExistence(timeout: 3))

        // Verify direct Settle via friend actions menu, then reopen again
        let actionsMenu = app.buttons["detail.friendActions.0"]
        XCTAssertTrue(actionsMenu.waitForExistence(timeout: 3))
        actionsMenu.tap()
        let settleButton = app.buttons["detail.settle.0"].waitForExistence(timeout: 2)
            ? app.buttons["detail.settle.0"]
            : app.buttons["Mark settled"]
        XCTAssertTrue(settleButton.exists)
        settleButton.tap()
        XCTAssertTrue(settledBadge.waitForExistence(timeout: 3))
        XCTAssertTrue(reopenButton.waitForExistence(timeout: 3))
        reopenButton.tap()
        XCTAssertTrue(app.staticTexts["$10.00 remaining"].waitForExistence(timeout: 3))

        // Record an overpayment of $35 from B (who owes $30)
        app.buttons["detail.repay.1"].tap()
        enterRepaymentAmount(35_00)
        XCTAssertTrue(app.buttons["repayment.save"].isEnabled)
        app.buttons["repayment.save"].tap()

        let overpaidPredicate = NSPredicate(
            format: "label CONTAINS %@ OR label CONTAINS %@",
            "Paid +$5.00",
            "Paid in full, $5.00 extra"
        )
        XCTAssertTrue(app.staticTexts.matching(overpaidPredicate).firstMatch.waitForExistence(timeout: 3))

        // Verify Home spending dropped by $35 (to $35.00) and remaining owed is A's $10.00
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$35.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$10.00")

        // Verify Bank received +$35.00 (total $55.00 with A's $20.00 repayment)
        app.tabBars.buttons["Accounts"].tap()
        let bank = app.buttons["accounts.Bank"]
        XCTAssertTrue(bank.waitForExistence(timeout: 3))
        XCTAssertTrue(bank.label.contains("$55.00"))
        bank.tap()
        let latestReceipt = app.buttons["account.entry.0"]
        XCTAssertTrue(latestReceipt.waitForExistence(timeout: 3))
        XCTAssertTrue(latestReceipt.label.contains("+$35.00"))
        XCTAssertTrue(latestReceipt.label.contains("B"))
    }

    func testFixedShareSurvivesRelaunchAndRepaymentFromDetails() {
        launch()
        startDinner()
        app.buttons["expense.split"].tap()
        field("split.name", "Lee")
        app.buttons["split.add"].tap()
        app.descendants(matching: .any)["split.mode"].buttons["Custom"].tap()
        app.buttons["split.done"].tap()
        app.buttons["expense.save"].tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        app.terminate()
        app.launch()
        app.buttons["home.expense.0"].tap()
        app.buttons["detail.edit"].tap()
        enterAmount(120_00)
        app.buttons["expense.save"].tap()
        app.buttons["detail.repay.0"].tap()
        let repaymentAmount = app.buttons["repayment.amount"]
        XCTAssertTrue(repaymentAmount.waitForExistence(timeout: 3))
        XCTAssertEqual(repaymentAmount.value as? String, "50.00")
        selectRepaymentAccount("Wallet")
        app.buttons["repayment.save"].tap()
        XCTAssertTrue(app.staticTexts["Paid in full"].waitForExistence(timeout: 3))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$70.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "-$70.00")
        XCTAssertTrue(app.buttons["home.expense.0"].label.contains("$70.00"))
        XCTAssertFalse(app.staticTexts["home.owed"].exists)
        app.tabBars.buttons["Accounts"].tap()
        XCTAssertTrue(app.buttons["accounts.Wallet"].label.contains("$50.00"))
        XCTAssertTrue(app.buttons["accounts.Card"].label.contains("$120.00"))
        app.buttons["accounts.Wallet"].tap()
        let search = app.searchFields.firstMatch
        if !search.isHittable { app.swipeDown() }
        search.tap()
        search.typeText("Missing")
        XCTAssertTrue(app.buttons["account.entry.0"].waitForNonExistence(timeout: 3))
        search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 7))
        search.typeText("Lee")
        let receipt = app.buttons["account.entry.0"]
        XCTAssertTrue(receipt.waitForExistence(timeout: 3))
        XCTAssertTrue(receipt.label.contains("Dinner"))
        XCTAssertTrue(receipt.label.contains("Lee"))
        receipt.tap()
        XCTAssertTrue(app.staticTexts["Paid in full"].waitForExistence(timeout: 3))
    }

    func testAccountTypesArchiveAndNetWorth() {
        launch()
        app.tabBars.buttons["Accounts"].tap()
        for (name, kind, opening) in [("Portfolio", "Investment", "50000"), ("Mortgage", "Loan", "12500")] {
            app.buttons["accounts.add"].tap()
            field("account.name", name)
            choose("account.type", kind)
            calcAmount("account.opening", opening)
            app.buttons["account.save"].tap()
            let created = app.buttons["accounts.\(name)"]
            reveal(created)
            XCTAssertTrue(created.waitForExistence(timeout: 3))
        }

        let summary = app.descendants(matching: .any)["accounts.summary"].firstMatch
        reveal(summary, up: false)
        XCTAssertTrue(summary.waitForExistence(timeout: 3))
        for text in ["Net worth", "$375.00", "Available", "$0.00", "Debt", "$125.00"] {
            XCTAssertTrue(summary.label.contains(text), summary.label)
        }
        let portfolio = app.buttons["accounts.Portfolio"]
        reveal(portfolio)
        portfolio.swipeLeft()
        app.buttons["accounts.archive.Portfolio"].tap()
        let archivedHeader = app.staticTexts["Archived"]
        reveal(archivedHeader)
        XCTAssertTrue(archivedHeader.waitForExistence(timeout: 3))
        XCTAssertTrue(portfolio.exists)
        reveal(summary, up: false)
        XCTAssertTrue(summary.label.contains("$375.00"))

        app.tabBars.buttons["Home"].tap()
        app.buttons["home.add"].tap()
        app.buttons["tray.field.account"].tap()
        XCTAssertTrue(app.buttons["tray.account.Mortgage"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tray.account.Portfolio"].exists)
    }

    func testCreateCardAndChangeName() {
        launch()
        app.tabBars.buttons["Accounts"].tap()
        app.buttons["accounts.add"].tap()
        field("account.name", "Travel")
        choose("account.type", "Credit card")
        calcAmount("account.opening", "12345")
        app.buttons["account.save"].tap()
        let card = app.buttons["accounts.Travel"]
        reveal(card)
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        XCTAssertTrue(card.label.contains("$123.45"))
        XCTAssertTrue(card.label.contains("Amount owed"))
        card.tap()
        app.buttons["account.edit"].tap()
        field("account.name", "Business", replacing: true)
        app.buttons["account.save"].tap()
        app.terminate()
        app.launch()
        app.tabBars.buttons["Accounts"].tap()
        let business = app.buttons["accounts.Business"]
        reveal(business)
        XCTAssertTrue(business.waitForExistence(timeout: 3))
        XCTAssertTrue(business.label.contains("$123.45"))
        XCTAssertFalse(app.buttons["accounts.Travel"].exists)
    }

    func testCustomCategorySubcategoryAndRename() {
        launch()
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 6))
        app.buttons["home.add"].tap()
        enterDigits("1250")
        app.buttons["calc.key.ok"].tap()
        app.buttons["tray.account.Wallet"].tap()
        app.buttons["tray.category.edit"].tap()
        app.buttons["categories.group.Transportation"].tap()
        app.buttons["categories.addChild"].tap()
        field("categories.name", "Grab")
        app.buttons["categories.save"].tap()
        XCTAssertTrue(app.buttons["categories.child.Grab"].waitForExistence(timeout: 3))
        app.navigationBars["Transportation"].buttons.element(boundBy: 0).tap()
        app.buttons["categories.done"].tap()

        app.buttons["tray.category.Transportation"].tap()
        let grab = app.buttons["tray.subcategory.Grab"]
        XCTAssertTrue(grab.waitForExistence(timeout: 3))
        grab.tap()
        XCTAssertTrue(app.buttons["tray.field.category"].label.contains("Transportation/Grab"))
        app.buttons["expense.save"].tap()
        let row = app.buttons["home.expense.0"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("Transportation/Grab"))

        app.tabBars.buttons["Settings"].tap()
        app.buttons["settings.categories"].tap()
        app.buttons["categories.group.Transportation"].tap()
        app.buttons["categories.child.Grab"].tap()
        field("categories.name", "Rideshare", replacing: true)
        app.buttons["categories.save"].tap()
        XCTAssertTrue(app.buttons["categories.child.Rideshare"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("Transportation/Rideshare"))
        row.tap()
        let renamed = NSPredicate(format: "label CONTAINS %@", "Transportation/Rideshare")
        XCTAssertTrue(app.staticTexts.matching(renamed).firstMatch.waitForExistence(timeout: 3))
    }

    func testTrayModeTransportationBusAndCalculator() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))
        app.buttons["home.add"].tap()

        // New transactions start on Amount in native flow
        XCTAssertTrue(app.buttons["calc.key.1"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["tray.field.amount"].label.contains("0.00"))
        for key in [
            "calc.key.1", "calc.key.2", "calc.key.5", "calc.key.0",
            "calc.key.plus",
            "calc.key.3", "calc.key.5", "calc.key.0",
            "calc.key.eq"
        ] {
            app.buttons[key].tap()
        }
        XCTAssertTrue(app.buttons["tray.field.amount"].label.contains("16.00"))

        // Step forward from Amount -> Account using tray.next
        XCTAssertTrue(app.buttons["tray.next"].waitForExistence(timeout: 3))
        app.buttons["tray.next"].tap()
        XCTAssertTrue(app.buttons["tray.account.Wallet"].waitForExistence(timeout: 3))

        // Select Wallet -> advances to Category
        app.buttons["tray.account.Wallet"].tap()
        XCTAssertTrue(app.buttons["tray.category.Transportation"].waitForExistence(timeout: 3))

        // Expand Transportation inline sub-grid and select Bus -> Transportation/Bus -> advances to Note
        app.buttons["tray.category.Transportation"].tap()
        let bus = app.buttons["tray.subcategory.Bus"]
        XCTAssertTrue(bus.waitForExistence(timeout: 3))
        bus.tap()
        XCTAssertTrue(app.buttons["tray.field.category"].label.contains("Transportation/Bus"))

        let note = app.textFields["tray.field.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        note.tap()
        note.typeText("Airport bus")
        app.buttons["keyboard.done"].tap()

        app.buttons["expense.save"].tap()

        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$16.00")
        let row = app.buttons["home.expense.0"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("Airport bus"))
        XCTAssertTrue(row.label.contains("Wallet"))

        row.tap()
        let categoryPredicate = NSPredicate(format: "label CONTAINS %@", "Transportation/Bus")
        XCTAssertTrue(app.staticTexts.matching(categoryPredicate).firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["detail.delete"].waitForExistence(timeout: 3))
    }

    func testMoneyManagerAddFlowAndCalendarDatePicker() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))
        app.buttons["home.add"].tap()

        // 1. Amount -> $42.50 -> Next advances to Account
        XCTAssertTrue(app.buttons["calc.key.1"].waitForExistence(timeout: 3))
        enterDigits("4250")
        app.buttons["calc.key.ok"].tap()

        // 2. Account -> Wallet -> advances to Category
        let wallet = app.buttons["tray.account.Wallet"]
        XCTAssertTrue(wallet.waitForExistence(timeout: 3))
        wallet.tap()

        // 3. Category -> Food/Dinner -> advances to Note
        let food = app.buttons["tray.category.Food"]
        XCTAssertTrue(food.waitForExistence(timeout: 3))
        food.tap()
        let dinner = app.buttons["tray.subcategory.Dinner"]
        XCTAssertTrue(dinner.waitForExistence(timeout: 3))
        dinner.tap()

        // 4. Note focused
        let note = app.textFields["tray.field.note"]
        XCTAssertTrue(note.waitForExistence(timeout: 3))
        note.tap()
        note.typeText("Coffee run")
        app.buttons["keyboard.done"].tap()

        // 5. Open calendar date picker, jump month/year, tap Today
        app.buttons["tray.field.date"].tap()
        XCTAssertTrue(app.buttons["tray.date.today"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["calendarPicker.monthYear"].waitForExistence(timeout: 3))
        app.buttons["calendarPicker.monthYear"].tap()
        XCTAssertTrue(app.buttons["calendarPicker.thisMonth"].waitForExistence(timeout: 3))
        app.buttons["calendarPicker.thisMonth"].tap()
        app.buttons["tray.date.today"].tap()
        app.buttons["tray.close"].tap()
        XCTAssertTrue(app.buttons["tray.date.today"].waitForNonExistence(timeout: 3))

        // 6. Save and verify on Home
        app.buttons["expense.save"].tap()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$42.50")
        let row = app.buttons["home.expense.0"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("Coffee run"))
        XCTAssertTrue(row.label.contains("Wallet"))
    }

    func testForeignCurrencyBiDirectionalFX() {
        launch()
        app.buttons["home.add"].tap()
        app.buttons["tray.field.account"].tap()
        app.buttons["tray.account.Card"].tap()
        app.buttons["tray.field.amount"].tap()
        app.buttons["fx.currency.SGD"].tap()
        enterDigits("10000")
        app.buttons["fx.converted.button"].tap()
        enterDigits("30000")
        let rate = app.buttons["fx.field.rate"]
        XCTAssertTrue(rate.label.hasSuffix("3"))
        rate.tap()
        enterDigits("3")
        app.buttons["calc.key.dot"].tap()
        enterDigits("25")
        let converted = app.buttons["fx.field.converted"]
        XCTAssertTrue(converted.label.contains("USD 325.00"))
        converted.tap()
        enterDigits("30000")
        XCTAssertTrue(rate.label.hasSuffix("3"))
        app.buttons["expense.save"].tap()

        let row = app.buttons["home.expense.0"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("$300.00"))
        XCTAssertFalse(row.label.contains("SGD"))
        XCTAssertFalse(row.label.contains("≈"))
        row.tap()
        for text in ["300.00", "Originally", "100.00", "1 SGD = 3 USD"] {
            let match = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text))
            XCTAssertTrue(match.firstMatch.waitForExistence(timeout: 3), text)
        }
        app.buttons["detail.edit"].tap()
        XCTAssertTrue(app.buttons["tray.field.amount"].label.contains("SGD"))
        XCTAssertTrue(app.buttons["tray.field.amount"].label.contains("100.00"))
        XCTAssertTrue(app.buttons["fx.converted.button"].label.contains("USD 300.00"))
    }

    func testIncomeAndTransferFlows() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))

        // Record $500.00 Income into Bank
        app.buttons["home.add"].tap()
        let kindPicker = app.descendants(matching: .any)["expense.kind"]
        XCTAssertTrue(kindPicker.waitForExistence(timeout: 3))
        kindPicker.buttons["Income"].tap()
        XCTAssertFalse(app.buttons["expense.split"].exists)
        app.buttons["tray.field.account"].tap()
        app.buttons["tray.account.Bank"].tap()
        enterAmount(500_00, note: "Paycheck")
        app.buttons["expense.save"].tap()

        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        let income = app.staticTexts["home.income"]
        XCTAssertTrue(income.waitForExistence(timeout: 3))
        XCTAssertEqual(income.label, "$500.00")
        let balance = app.staticTexts["home.balance"]
        XCTAssertTrue(balance.waitForExistence(timeout: 3))
        XCTAssertEqual(balance.label, "+$500.00")

        // Record $120.00 Transfer from Bank to Wallet
        app.buttons["home.add"].tap()
        XCTAssertTrue(kindPicker.waitForExistence(timeout: 3))
        kindPicker.buttons["Transfer"].tap()
        XCTAssertFalse(app.buttons["expense.split"].exists)
        app.buttons["tray.field.from"].tap()
        app.buttons["tray.account.Bank"].tap()
        app.buttons["tray.account.Wallet"].tap()
        enterAmount(120_00, note: "ATM withdrawal")
        app.buttons["expense.save"].tap()

        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        XCTAssertEqual(app.staticTexts["home.income"].label, "$500.00")
        XCTAssertEqual(app.staticTexts["home.balance"].label, "+$500.00")

        // Verify Insights Income breakdown picker (Income | Spending)
        app.tabBars.buttons["Insights"].tap()
        let breakdownPicker = app.segmentedControls["insights.breakdown.mode"]
        reveal(breakdownPicker, maxSwipes: 5)
        XCTAssertTrue(breakdownPicker.waitForExistence(timeout: 3))
        breakdownPicker.buttons["Income"].tap()
        let incomeTotal = app.staticTexts["insights.income"]
        XCTAssertTrue(incomeTotal.waitForExistence(timeout: 3))
        XCTAssertEqual(incomeTotal.label, "$500.00")
        breakdownPicker.buttons["Spending"].tap()

        // Verify Accounts tab reflects Bank = $380.00 and Wallet = $120.00
        app.tabBars.buttons["Accounts"].tap()
        XCTAssertTrue(app.buttons["accounts.Bank"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["accounts.Bank"].label.contains("$380.00"))
        XCTAssertTrue(app.buttons["accounts.Wallet"].label.contains("$120.00"))
    }
}

extension FinanceUITests {
    func testRecurringInstallmentDueQueueConfirm() {
        launch()
        startDinner(cents: 45_00)
        XCTAssertTrue(app.buttons["expense.repInst"].waitForExistence(timeout: 3))
        app.buttons["expense.repInst"].tap()
        let type = app.segmentedControls["schedule.type"]
        XCTAssertTrue(type.waitForExistence(timeout: 4))
        type.buttons["Installment"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["schedule.installments"].waitForExistence(timeout: 3))
        app.buttons["schedule.save"].tap()

        let confirm = app.buttons["dueQueue.confirm.0"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
        XCTAssertFalse(app.buttons["home.expense.0"].exists)
        confirm.tap()
        let post = app.buttons["dueQueue.post"]
        XCTAssertTrue(post.waitForExistence(timeout: 3))
        post.tap()

        let row = app.buttons["home.expense.0"]
        XCTAssertTrue(row.waitForExistence(timeout: 4))
        XCTAssertTrue(row.label.contains("Dinner"))
        XCTAssertTrue(row.label.contains("$45.00"))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$45.00")
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 3))
        app.tabBars.buttons["Settings"].tap()
        app.buttons["settings.schedules"].tap()
        let plan = app.buttons["schedules.row.Dinner"]
        XCTAssertTrue(plan.waitForExistence(timeout: 4))
        XCTAssertTrue(plan.label.contains("1/3 · 2 left"), plan.label)
    }

    func testAppearanceModePresetsAndSettingsVersionFooter() {
        launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6))
        settings.tap()

        let appearanceRow = app.buttons["settings.appearance"]
        XCTAssertTrue(appearanceRow.waitForExistence(timeout: 4))
        XCTAssertTrue(appearanceRow.label.contains("Evergreen"), appearanceRow.label)
        appearanceRow.tap()

        let preview = app.descendants(matching: .any)["appearance.preview"]
        XCTAssertTrue(preview.waitForExistence(timeout: 4))

        let darkMode = app.buttons["appearance.mode.dark"]
        XCTAssertTrue(darkMode.waitForExistence(timeout: 3))
        darkMode.tap()
        XCTAssertTrue(darkMode.isSelected)

        let oceanPreset = app.buttons["appearance.preset.ocean"]
        for _ in 0..<3 where !oceanPreset.isHittable { app.swipeUp() }
        XCTAssertTrue(oceanPreset.waitForExistence(timeout: 3))
        oceanPreset.tap()
        XCTAssertTrue(oceanPreset.isSelected)

        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(appearanceRow.waitForExistence(timeout: 4))
        XCTAssertTrue(appearanceRow.label.contains("Ocean"), appearanceRow.label)

        let footer = app.staticTexts["settings.versionFooter"]
        for _ in 0..<4 where !footer.exists || !footer.isHittable { app.swipeUp() }
        XCTAssertTrue(footer.waitForExistence(timeout: 3))
        XCTAssertTrue(footer.label.hasPrefix("bro-finance v"), footer.label)
        XCTAssertTrue(footer.label.contains("(build "), footer.label)

        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Accounts"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["accounts.summary"].waitForExistence(timeout: 3))
        app.tabBars.buttons["Insights"].tap()
        XCTAssertTrue(app.staticTexts["insights.net"].waitForExistence(timeout: 3))
    }

    func testSavingsGoalsPotGridOverspendGuardAndClose() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))

        // 1. Fund Bank with $500.00 income so Bank has liquid balance
        app.buttons["home.add"].tap()
        let kindPicker = app.descendants(matching: .any)["expense.kind"]
        XCTAssertTrue(kindPicker.waitForExistence(timeout: 3))
        kindPicker.buttons["Income"].tap()
        app.buttons["tray.field.account"].tap()
        app.buttons["tray.account.Bank"].tap()
        enterAmount(500_00, note: "Paycheck")
        app.buttons["expense.save"].tap()
        XCTAssertTrue(app.buttons["home.expense.0"].waitForExistence(timeout: 3))

        // 2. Create "Japan Trip" savings goal in Insights
        let insights = app.tabBars.buttons["Insights"]
        insights.tap()
        let addGoal = app.buttons["insights.addGoal"]
        for _ in 0..<3 where !addGoal.isHittable { app.swipeUp() }
        XCTAssertTrue(addGoal.waitForExistence(timeout: 3))
        addGoal.tap()
        field("goal.editor.name", "Japan Trip")
        calcAmount("goal.editor.target", "30000")
        app.buttons["goal.editor.save"].tap()

        // 3. Open pot tile and Top up $200.00 via calculator tray
        let potTile = app.buttons["insights.goal.Japan Trip"]
        for _ in 0..<3 where !potTile.isHittable { app.swipeUp() }
        XCTAssertTrue(potTile.waitForExistence(timeout: 4))
        potTile.tap()
        app.buttons["goal.detail.topUp"].tap()
        app.buttons["goal.movement.account.Bank"].tap()
        enterDigits("20000")
        app.buttons["goal.movement.save"].tap()
        XCTAssertTrue(app.staticTexts["goal.detail.saved"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["goal.detail.saved"].label, "$200.00")

        // 4. Verify Home shows GoalMovementRow without affecting spending, and Account Details shows movement
        app.tabBars.buttons["Home"].tap()
        let homeMovement = app.buttons["home.goalMovement.0"]
        XCTAssertTrue(homeMovement.waitForExistence(timeout: 4))
        XCTAssertTrue(homeMovement.label.contains("Bank → Japan Trip"), homeMovement.label)
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")

        app.tabBars.buttons["Accounts"].tap()
        let bankRow = app.buttons["accounts.Bank"]
        XCTAssertTrue(bankRow.waitForExistence(timeout: 4))
        XCTAssertTrue(bankRow.label.contains("Reserved $200.00"), bankRow.label)
        bankRow.tap()
        let accountMovement = app.buttons["account.entry.0"]
        XCTAssertTrue(accountMovement.waitForExistence(timeout: 4))
        XCTAssertTrue(accountMovement.label.contains("Bank → Japan Trip"), accountMovement.label)

        // 5. Trigger Overspend Guard by spending $400.00 from Bank ($300.00 available -> $100.00 shortfall)
        app.tabBars.buttons["Home"].tap()
        app.buttons["home.add"].tap()
        enterDigits("40000")
        app.buttons["calc.key.ok"].tap()
        app.buttons["tray.account.Bank"].tap()
        app.buttons["tray.category.Food"].tap()
        app.buttons["tray.subcategory.Dinner"].tap()
        app.buttons["expense.save"].tap()

        let autoFill = app.buttons["overspend.autofill.Bank"]
        XCTAssertTrue(autoFill.waitForExistence(timeout: 4))
        autoFill.tap()
        app.buttons["overspend.confirm"].tap()
        XCTAssertTrue(app.staticTexts["home.spent"].wait(for: \.label, toEqual: "$400.00", timeout: 4))

        // 6. Close goal to respective accounts and verify Completed & Closed archive row
        insights.tap()
        let backToDetail = app.buttons["goal.detail.close"]
        if !backToDetail.exists {
            for _ in 0..<3 where !potTile.isHittable { app.swipeUp() }
            potTile.tap()
        }
        XCTAssertTrue(app.buttons["goal.detail.close"].waitForExistence(timeout: 4))
        app.buttons["goal.detail.close"].tap()
        let closeConfirm = app.buttons["goal.close.confirm"]
        XCTAssertTrue(closeConfirm.waitForExistence(timeout: 3))
        closeConfirm.tap()
        XCTAssertTrue(closeConfirm.waitForNonExistence(timeout: 4))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let closedToggle = app.buttons["insights.closedGoals.toggle"]
        for _ in 0..<3 where !closedToggle.isHittable { app.swipeUp() }
        XCTAssertTrue(closedToggle.waitForExistence(timeout: 4))
        closedToggle.tap()
        let closedRow = app.buttons["insights.closedGoal.Japan Trip"]
        XCTAssertTrue(closedRow.waitForExistence(timeout: 4))
        XCTAssertTrue(closedRow.label.contains("$100.00"), closedRow.label)
    }

    func testInvestmentValuationFlowAndInvestmentsSection() {
        launch()
        app.tabBars.buttons["Accounts"].tap()

        // Create an Investment account with $1,000.00 opening balance
        app.buttons["accounts.add"].tap()
        field("account.name", "VOO")
        choose("account.type", "Investment")
        calcAmount("account.opening", "100000")
        app.buttons["account.save"].tap()

        let investmentsSummary = app.descendants(matching: .any)["accounts.investments.summary"].firstMatch
        for _ in 0..<3 where !investmentsSummary.exists { app.swipeUp() }
        XCTAssertTrue(investmentsSummary.waitForExistence(timeout: 4))
        XCTAssertTrue(investmentsSummary.label.contains("$1,000.00"), investmentsSummary.label)

        let vooRow = app.buttons["accounts.VOO"]
        for _ in 0..<3 where !vooRow.isHittable { app.swipeUp() }
        XCTAssertTrue(vooRow.waitForExistence(timeout: 4))
        vooRow.tap()

        // Update Value using New value mode ($1,150.00 -> +$150.00 / +15.00%)
        let updateButton = app.buttons["investment.updateValue"]
        XCTAssertTrue(updateButton.waitForExistence(timeout: 4))
        updateButton.tap()

        enterDigits("115000")
        let preview = app.descendants(matching: .any)["valuation.preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        XCTAssertTrue(preview.label.contains("+$150.00"), preview.label)
        XCTAssertTrue(preview.label.contains("+15.00%"), preview.label)
        app.buttons["valuation.save"].tap()

        let totalGain = app.descendants(matching: .any)["investment.kpi.totalGain"].firstMatch
        XCTAssertTrue(totalGain.waitForExistence(timeout: 4))
        XCTAssertTrue(totalGain.label.contains("+$150.00"), totalGain.label)
        let totalReturn = app.descendants(matching: .any)["investment.kpi.totalReturn"].firstMatch
        XCTAssertTrue(totalReturn.label.contains("+15.00%"), totalReturn.label)

        let firstValuation = app.buttons["investment.valuation.0"]
        for _ in 0..<3 where !firstValuation.isHittable { app.swipeUp() }
        XCTAssertTrue(firstValuation.waitForExistence(timeout: 4))
        XCTAssertTrue(firstValuation.label.contains("$1,150.00"), firstValuation.label)

        // Update Value using Return % mode (0.00% saves cleanly with zero-value support)
        for _ in 0..<3 where !updateButton.isHittable { app.swipeDown() }
        updateButton.tap()
        app.buttons["valuation.mode.returnPercent"].tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 3))
        XCTAssertTrue(preview.label.contains("$1,150.00"), preview.label)
        XCTAssertTrue(app.buttons["valuation.save"].isEnabled)
        app.buttons["valuation.save"].tap()

        // Edit and delete the latest valuation row
        for _ in 0..<3 where !firstValuation.isHittable { app.swipeUp() }
        XCTAssertTrue(firstValuation.waitForExistence(timeout: 4))
        firstValuation.tap()
        let deleteButton = app.buttons["valuation.delete"]
        for _ in 0..<3 where !deleteButton.isHittable { app.swipeUp() }
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 4))
        deleteButton.tap()
        app.alerts.buttons["valuation.deleteConfirm"].firstMatch.tap()

        // Navigate back and verify Section("Investments") portfolio summary reflects $1,150.00 and +$150.00
        app.navigationBars.buttons.element(boundBy: 0).tap()
        for _ in 0..<3 where !investmentsSummary.exists { app.swipeUp() }
        XCTAssertTrue(investmentsSummary.waitForExistence(timeout: 4))
        XCTAssertTrue(investmentsSummary.label.contains("$1,150.00"), investmentsSummary.label)
        XCTAssertTrue(investmentsSummary.label.contains("+$150.00"), investmentsSummary.label)
    }

    func testReceiptsCardFourSourceMenuAndGalleryAndVersionFooter() {
        launch()
        XCTAssertTrue(app.buttons["home.add"].waitForExistence(timeout: 6))
        app.buttons["home.add"].tap()

        // Close the initial tray and tap the compact Receipt chip directly.
        if app.buttons["tray.close"].waitForExistence(timeout: 2) {
            app.buttons["tray.close"].tap()
        }

        // Production build must never show prototype sample-generator clutter.
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Generate Sample Receipt")).count, 0)

        let addReceipt = app.buttons["expense.receipts.add"]
        XCTAssertTrue(addReceipt.waitForExistence(timeout: 3))
        addReceipt.tap()

        for title in ["Take Photo", "Choose from Photos", "Choose from Files", "Scan Document"] {
            XCTAssertTrue(app.buttons[title].waitForExistence(timeout: 3), "Expected receipt source: \(title)")
        }

        // Dismiss menu & cancel transaction form.
        app.buttons["expense.cancel"].tap()
        if app.buttons["expense.cancel"].exists {
            app.buttons["expense.cancel"].tap()
        }

        // Navigate to Settings -> Receipts Gallery and verify storage summary + empty state.
        app.tabBars.buttons["Settings"].tap()
        let galleryRow = app.buttons["settings.receiptsGallery"]
        XCTAssertTrue(galleryRow.waitForExistence(timeout: 4))
        galleryRow.tap()

        XCTAssertTrue(app.descendants(matching: .any)["receipts.gallery.summary"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["receipts.gallery.count"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["receipts.gallery.count"].label, "0")
        XCTAssertTrue(app.descendants(matching: .any)["receipts.gallery.empty"].waitForExistence(timeout: 3))

        // Back in Settings, verify Info.plist dynamic MARKETING_VERSION / CURRENT_PROJECT_VERSION are intact.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let footer = app.staticTexts["settings.versionFooter"]
        for _ in 0..<4 where !footer.exists || !footer.isHittable { app.swipeUp() }
        XCTAssertTrue(footer.waitForExistence(timeout: 3))
        XCTAssertTrue(footer.label.hasPrefix("bro-finance v"), footer.label)
        XCTAssertTrue(footer.label.contains("(build "), footer.label)
        XCTAssertFalse(footer.label.contains("v1.0 (build 1)"), footer.label)
    }

    func testBalanceHistoryNavigationGranularityMetricsAndCategoryBreakdown() {
        launch()
        // Log a $100.00 Food/Dinner expense on Card so Net Worth History has real cash flow & categories.
        startDinner()
        app.buttons["expense.save"].tap()
        XCTAssertTrue(app.buttons["home.expense.0"].waitForExistence(timeout: 4))

        // Navigate to Accounts and open Net Worth History by tapping the hero card.
        app.tabBars.buttons["Accounts"].tap()
        let summaryHero = app.buttons["accounts.summary"]
        XCTAssertTrue(summaryHero.waitForExistence(timeout: 4))
        summaryHero.tap()

        XCTAssertTrue(app.navigationBars["Net Worth History"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["history.headlineValue"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.descendants(matching: .any)["history.chart"].waitForExistence(timeout: 3))

        // Switch granularity via native Liquid Glass toolbar [W/M/Y] menu.
        let granularityMenu = app.buttons["history.granularityMenu"]
        XCTAssertTrue(granularityMenu.waitForExistence(timeout: 3))
        granularityMenu.tap()
        app.buttons["history.granularity.week"].tap()
        granularityMenu.tap()
        app.buttons["history.granularity.year"].tap()
        granularityMenu.tap()
        app.buttons["history.granularity.month"].tap()

        // Step backwards & forwards across periods and tap a period pill.
        let prevButton = app.buttons["history.prevPeriod"]
        let nextButton = app.buttons["history.nextPeriod"]
        XCTAssertTrue(prevButton.waitForExistence(timeout: 3))
        prevButton.tap()
        XCTAssertTrue(nextButton.isEnabled)
        nextButton.tap()

        // Switch across combined metric chips.
        for metric in ["available", "debt", "cashFlow", "netWorth"] {
            let chip = app.buttons["history.metric.\(metric)"]
            XCTAssertTrue(chip.waitForExistence(timeout: 3))
            chip.tap()
        }

        // Verify Categories breakdown & toggle to Transactions.
        let expensesCard = app.descendants(matching: .any)["history.categories.expenses"].firstMatch
        for _ in 0..<3 where !expensesCard.exists { app.swipeUp() }
        XCTAssertTrue(expensesCard.waitForExistence(timeout: 3))

        let detailToggle = app.segmentedControls["history.detailTab"]
        for _ in 0..<2 where !detailToggle.isHittable { app.swipeDown() }
        detailToggle.buttons["Transactions"].tap()
        let firstTxn = app.buttons["history.transaction.0"]
        for _ in 0..<2 where !firstTxn.exists { app.swipeUp() }
        XCTAssertTrue(firstTxn.waitForExistence(timeout: 3))
        XCTAssertTrue(firstTxn.label.contains("Dinner"), firstTxn.label)

        // Navigate back to Accounts -> Card -> tap Account Hero Card -> Card History.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let cardRow = app.buttons["accounts.Card"]
        reveal(cardRow)
        XCTAssertTrue(cardRow.waitForExistence(timeout: 4))
        cardRow.tap()
        let accountHero = app.buttons["account.hero"]
        XCTAssertTrue(accountHero.waitForExistence(timeout: 4))
        accountHero.tap()
        XCTAssertTrue(app.navigationBars["Card History"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["history.metric.balance"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["history.metric.reserved"].waitForExistence(timeout: 3))
    }

    func testShortcutsCatalogDefaultAccountTogglesAndUncategorizedSearchChip() {
        launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6))
        settings.tap()

        let shortcutsRow = app.buttons["settings.shortcuts"]
        XCTAssertTrue(shortcutsRow.waitForExistence(timeout: 4))
        XCTAssertTrue(shortcutsRow.label.contains("Ask Each Time"), shortcutsRow.label)
        shortcutsRow.tap()

        // Verify native ShortcutsLink, 2 ready-made shortcuts, and 4 Action Catalog cards
        XCTAssertTrue(app.descendants(matching: .any)["shortcuts.openApp"].firstMatch.waitForExistence(timeout: 4))
        for identifier in [
            "shortcuts.prebuilt.quickExpense",
            "shortcuts.prebuilt.addTransaction",
            "shortcuts.catalog.logTransaction",
            "shortcuts.catalog.openAddTransaction",
            "shortcuts.catalog.getAccountBalance",
            "shortcuts.catalog.contributeToSavingsGoal"
        ] {
            let item = app.descendants(matching: .any)[identifier].firstMatch
            for _ in 0..<4 where !item.exists { app.swipeUp() }
            XCTAssertTrue(item.waitForExistence(timeout: 3), "Expected Shortcuts catalog element: \(identifier)")
        }

        // Scroll back to top and choose Bank as Default Shortcut Account
        for _ in 0..<4 where !app.buttons["shortcuts.defaultAccount"].isHittable { app.swipeDown() }
        choose("shortcuts.defaultAccount", "Bank")

        // Scroll down to Accounts in Shortcuts and toggle Bank off -> resets Default to Ask Each Time
        let bankToggle = app.switches["shortcuts.accountToggle.Bank"]
        for _ in 0..<5 where !bankToggle.exists || !bankToggle.isHittable { app.swipeUp() }
        XCTAssertTrue(bankToggle.waitForExistence(timeout: 3))
        bankToggle.switches.firstMatch.tap()

        // Navigate back to Settings and verify Default reset to Ask Each Time
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(shortcutsRow.waitForExistence(timeout: 4))
        XCTAssertTrue(shortcutsRow.label.contains("Ask Each Time"), shortcutsRow.label)

        // Verify AccountEditor exposes displayAtShortcut toggle
        app.tabBars.buttons["Accounts"].tap()
        let walletRow = app.buttons["accounts.Wallet"]
        XCTAssertTrue(walletRow.waitForExistence(timeout: 4))
        walletRow.tap()
        app.buttons["account.edit"].tap()
        let accountToggle = app.switches["account.displayAtShortcut"]
        for _ in 0..<4 where !accountToggle.exists || !accountToggle.isHittable { app.swipeUp() }
        XCTAssertTrue(accountToggle.waitForExistence(timeout: 3))
        app.buttons["account.cancel"].tap()

        // Verify TransactionSearchView exposes dedicated Uncategorized filter chip
        app.tabBars.buttons["Home"].tap()
        app.buttons["home.search"].tap()
        let uncategorizedChip = app.buttons["search.uncategorized"]
        XCTAssertTrue(uncategorizedChip.waitForExistence(timeout: 4))
        uncategorizedChip.tap()
        XCTAssertTrue(uncategorizedChip.isSelected)
        uncategorizedChip.tap()
        XCTAssertFalse(uncategorizedChip.isSelected)
    }

    func testBackupSectionAndVersionFooter() {
        launch()
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 6))
        settings.tap()

        let exportButton = app.buttons["settings.exportBackup"]
        reveal(exportButton, maxSwipes: 5)
        XCTAssertTrue(exportButton.waitForExistence(timeout: 4))
        XCTAssertEqual(exportButton.label, "Export Backup")

        let csvButton = app.buttons["settings.exportCSV"]
        XCTAssertTrue(csvButton.waitForExistence(timeout: 3))

        let restoreButton = app.buttons["settings.restoreBackup"]
        XCTAssertTrue(restoreButton.waitForExistence(timeout: 3))
        XCTAssertEqual(restoreButton.label, "Restore Backup")

        let footer = app.staticTexts["settings.versionFooter"]
        reveal(footer, maxSwipes: 5)
        XCTAssertTrue(footer.waitForExistence(timeout: 3))
        XCTAssertEqual(footer.label, "bro-finance v0.6.0 (build 16)")
    }
}

extension FinanceUITests {
    func testCrossCurrencyRepaymentAndEditorialTrays() {
        launch()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 6))

        // Create an SGD receiving account to exercise cross-currency FX repayment.
        app.tabBars.buttons["Accounts"].tap()
        app.buttons["accounts.add"].tap()
        field("account.name", "SGD Bank")
        choose("account.currency", "SGD")
        app.buttons["account.save"].tap()
        XCTAssertTrue(app.buttons["accounts.SGD Bank"].waitForExistence(timeout: 3))

        // Record a $90.00 expense split equally among You, Sam, and Kai ($30.00 each).
        app.tabBars.buttons["Home"].tap()
        startDinner(cents: 90_00)
        splitDinner(friends: ["Sam", "Kai"])
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$90.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$60.00")

        // Open RepaymentSheet for Sam ($30.00) and verify Editorial hero + date chips/tray.
        app.buttons["home.repay.0"].tap()
        let repaymentAmount = app.buttons["repayment.amount"]
        XCTAssertTrue(repaymentAmount.waitForExistence(timeout: 3))
        XCTAssertEqual(repaymentAmount.value as? String, "30.00")

        let yesterdayChip = app.buttons["repayment.date.yesterday"]
        XCTAssertTrue(yesterdayChip.waitForExistence(timeout: 3))
        yesterdayChip.tap()
        let customDateChip = app.buttons["repayment.date"]
        customDateChip.tap()
        XCTAssertTrue(app.buttons["repayment.tray.prev"].waitForExistence(timeout: 3))
        app.buttons["repayment.date.today"].tap()
        XCTAssertTrue(app.buttons["calc.key.1"].waitForExistence(timeout: 3))

        // Switch receiving account to SGD Bank -> reveals cross-currency FX card.
        selectRepaymentAccount("SGD Bank")
        let fxCard = app.buttons["repayment.fx"]
        XCTAssertTrue(fxCard.waitForExistence(timeout: 3))
        fxCard.tap()

        // Edit Credited Amount to SGD 39.00 (39 / 30 = 1.3), then Exchange Rate to 1.5 (SGD 45.00).
        let creditedRow = app.buttons["repayment.creditedAmount"]
        let rateRow = app.buttons["repayment.exchangeRate"]
        XCTAssertTrue(creditedRow.waitForExistence(timeout: 3))
        XCTAssertTrue(rateRow.waitForExistence(timeout: 3))
        enterDigits("3900")
        XCTAssertTrue(rateRow.label.hasSuffix("1.3"), rateRow.label)

        rateRow.tap()
        enterDigits("1")
        app.buttons["calc.key.dot"].tap()
        enterDigits("5")
        XCTAssertTrue(creditedRow.label.contains("SGD 45.00"), creditedRow.label)

        // Clearing rate disables Save; reset restores a valid positive rate.
        app.buttons["calc.key.clear"].tap()
        XCTAssertFalse(app.buttons["repayment.save"].isEnabled)
        app.buttons["repayment.fx.reset"].tap()
        XCTAssertTrue(app.buttons["repayment.save"].isEnabled)

        // Re-apply 1.5 rate -> SGD 45.00 and save.
        rateRow.tap()
        enterDigits("1")
        app.buttons["calc.key.dot"].tap()
        enterDigits("5")
        XCTAssertTrue(creditedRow.label.contains("SGD 45.00"), creditedRow.label)
        app.buttons["repayment.save"].tap()

        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$60.00")
        XCTAssertEqual(app.staticTexts["home.owed"].label, "$30.00")

        app.tabBars.buttons["Accounts"].tap()
        let sgdBank = app.buttons["accounts.SGD Bank"]
        XCTAssertTrue(sgdBank.waitForExistence(timeout: 3))
        XCTAssertTrue(sgdBank.label.contains("45.00"), sgdBank.label)
    }
}

extension FinanceUITests {
    func testV4CreditCardLoanSyncRateAndGroupedAccounts() {
        launch()
        app.tabBars.buttons["Accounts"].tap()

        // 1. Configure Credit Card limit and due date rule (auto-enables statement day).
        let cardRow = app.buttons["accounts.Card"]
        reveal(cardRow)
        XCTAssertTrue(cardRow.waitForExistence(timeout: 4))
        cardRow.tap()
        app.buttons["account.edit"].tap()

        calcAmount("account.cc.limit", "500000")

        let dueModePicker = app.buttons["account.cc.dueMode"]
        reveal(dueModePicker)
        choose("account.cc.dueMode", "Days after statement")
        app.buttons["account.save"].tap()

        let ccCard = app.descendants(matching: .any)["account.cc.card"].firstMatch
        XCTAssertTrue(ccCard.waitForExistence(timeout: 4))
        let limitMatch = NSPredicate(format: "label CONTAINS %@", "$5,000.00")
        XCTAssertTrue(app.staticTexts.matching(limitMatch).firstMatch.waitForExistence(timeout: 3))
        let dueMatch = NSPredicate(format: "label CONTAINS %@", "Next due date")
        XCTAssertTrue(app.staticTexts.matching(dueMatch).firstMatch.waitForExistence(timeout: 3))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        reveal(cardRow)
        XCTAssertTrue(cardRow.waitForExistence(timeout: 3))
        XCTAssertTrue(cardRow.label.contains("Available $5,000.00"), cardRow.label)

        // 2. Create a Reducing-balance Loan excluded from totals, then Sync Balance & Update Rate.
        app.buttons["accounts.add"].tap()
        field("account.name", "Home Loan")
        choose("account.type", "Loan")

        let includeToggle = app.switches["account.includeInTotals"]
        reveal(includeToggle)
        setToggle(includeToggle, on: false)

        calcAmount("account.opening", "10000000")

        let methodPicker = app.buttons["account.loan.method"]
        reveal(methodPicker)
        choose("account.loan.method", "Reducing balance (Mortgage / EIR)")

        calcAmount("account.loan.principal", "10000000")

        let rateField = app.textFields["account.loan.rate"]
        reveal(rateField)
        field("account.loan.rate", "4.20")

        // Typeable loan period (replaces the 1-step stepper) with a live years badge.
        let tenureField = app.textFields["account.loan.tenure"]
        reveal(tenureField)
        XCTAssertTrue(tenureField.waitForExistence(timeout: 3))
        XCTAssertEqual(tenureField.value as? String, "60")
        field("account.loan.tenure", "420", replacing: true)
        if app.buttons["keyboard.hide"].exists {
            app.buttons["keyboard.hide"].tap()
        }

        // Daily-rest auto-interest reveals the billing day picker and enables a start date.
        let accrualPicker = app.buttons["account.loan.accrual"]
        reveal(accrualPicker)
        choose("account.loan.accrual", "Daily rest (÷ 365)")
        let billingDayPicker = app.buttons["account.loan.billingDay"]
        reveal(billingDayPicker)
        XCTAssertTrue(billingDayPicker.waitForExistence(timeout: 3))
        app.buttons["account.save"].tap()

        let summary = app.descendants(matching: .any)["accounts.summary"].firstMatch
        reveal(summary, up: false)
        XCTAssertTrue(summary.waitForExistence(timeout: 3))
        XCTAssertFalse(summary.label.contains("$100,000.00"), summary.label)

        let loanRow = app.buttons["accounts.Home Loan"]
        reveal(loanRow, maxSwipes: 5)
        XCTAssertTrue(loanRow.waitForExistence(timeout: 4))
        XCTAssertTrue(loanRow.label.contains("Excluded from totals"), loanRow.label)
        XCTAssertTrue(loanRow.label.contains("4.20%"), loanRow.label)
        loanRow.tap()

        XCTAssertTrue(app.descendants(matching: .any)["account.loan.card"].firstMatch.waitForExistence(timeout: 4))

        let syncButton = app.buttons["loan.syncBalance"]
        reveal(syncButton)
        syncButton.tap()
        XCTAssertTrue(app.staticTexts["loan.sync.amount"].waitForExistence(timeout: 3))
        app.buttons["calc.key.clear"].tap()
        enterDigits("9500000")
        app.buttons["loan.sync.save"].tap()

        let hero = app.buttons["account.hero"]
        reveal(hero, up: false)
        XCTAssertTrue(hero.waitForExistence(timeout: 4))
        XCTAssertTrue(hero.label.contains("$95,000.00"), hero.label)

        let updateRateButton = app.buttons["loan.updateRate"]
        reveal(updateRateButton)
        updateRateButton.tap()
        XCTAssertTrue(app.textFields["loan.rate.value"].waitForExistence(timeout: 3))
        field("loan.rate.value", "4.50", replacing: true)
        app.buttons["loan.rate.save"].tap()

        let updatedRate = NSPredicate(format: "label CONTAINS %@", "4.50%")
        XCTAssertTrue(app.staticTexts.matching(updatedRate).firstMatch.waitForExistence(timeout: 4))

        // 3. Open and save the grouped Accounts reorder sheet.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let reorderGroups = app.buttons["accounts.reorderGroups"]
        XCTAssertTrue(reorderGroups.waitForExistence(timeout: 3))
        reorderGroups.tap()
        XCTAssertTrue(app.navigationBars["Reorder groups"].waitForExistence(timeout: 3))
        let saveOrder = app.buttons["accounts.groupOrder.save"]
        XCTAssertTrue(saveOrder.waitForExistence(timeout: 3))
        saveOrder.tap()
        XCTAssertTrue(saveOrder.waitForNonExistence(timeout: 3))
    }

    func testV4TransferAsExpenseAndDetailMetadataCard() {
        launch()

        // 1. Add a Savings account eligible for Transfer-as-Expense.
        app.tabBars.buttons["Accounts"].tap()
        app.buttons["accounts.add"].tap()
        field("account.name", "Emergency")
        choose("account.type", "Savings")
        app.buttons["account.save"].tap()
        let emergencyRow = app.buttons["accounts.Emergency"]
        reveal(emergencyRow)
        XCTAssertTrue(emergencyRow.waitForExistence(timeout: 3))

        // 2. Enable Transfer-as-Expense in Settings -> Transfer-Expense Setting and choose Bills.
        app.tabBars.buttons["Settings"].tap()
        let transferExpenseRow = app.buttons["settings.transferExpense"]
        XCTAssertTrue(transferExpenseRow.waitForExistence(timeout: 4))
        transferExpenseRow.tap()

        let emergencyToggle = app.switches["transferExpense.Emergency"]
        setToggle(emergencyToggle, on: true)

        let categoryPicker = app.buttons["transferExpense.category.Emergency"]
        XCTAssertTrue(categoryPicker.waitForExistence(timeout: 3))
        choose("transferExpense.category.Emergency", "Bills")

        // 3. Record a $75.00 transfer from Bank to Emergency and verify Home + Detail metadata card.
        app.tabBars.buttons["Home"].tap()
        app.buttons["home.add"].tap()
        let kindPicker = app.descendants(matching: .any)["expense.kind"]
        XCTAssertTrue(kindPicker.waitForExistence(timeout: 3))
        kindPicker.buttons["Transfer"].tap()
        app.buttons["tray.field.from"].tap()
        app.buttons["tray.account.Bank"].tap()
        app.buttons["tray.account.Emergency"].tap()
        enterAmount(75_00, note: "Monthly save")
        app.buttons["expense.save"].tap()

        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$75.00")

        let row = app.buttons["home.expense.0"]
        XCTAssertTrue(row.waitForExistence(timeout: 3))
        XCTAssertTrue(row.label.contains("-$75.00"), row.label)
        XCTAssertTrue(row.label.contains("Bills"), row.label)

        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.metadataCard"].firstMatch.waitForExistence(timeout: 3))
        for expected in ["From, Bank", "To, Emergency", "Counted as, Expense · Bills"] {
            let match = NSPredicate(format: "label CONTAINS %@", expected)
            XCTAssertTrue(app.staticTexts.matching(match).firstMatch.waitForExistence(timeout: 3), expected)
        }
    }

    func testV4DisableableCategoriesAndNonDestructiveDeletion() {
        launch()

        // 1. Log a $20.00 Food/Dinner expense and verify Home '-' prefix + Detail metadata card.
        app.buttons["home.add"].tap()
        enterDigits("2000")
        app.buttons["calc.key.ok"].tap()
        app.buttons["tray.account.Wallet"].tap()
        app.buttons["tray.category.Food"].tap()
        app.buttons["tray.subcategory.Dinner"].tap()
        app.buttons["expense.save"].tap()

        let firstRow = app.buttons["home.expense.0"]
        XCTAssertTrue(firstRow.waitForExistence(timeout: 3))
        XCTAssertTrue(firstRow.label.contains("-$20.00"), firstRow.label)
        firstRow.tap()
        XCTAssertTrue(app.descendants(matching: .any)["detail.metadataCard"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Food/Dinner")).firstMatch.waitForExistence(timeout: 3)
        )
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 2. Disable parent category Apparel and subcategory Food/Breakfast, then verify both are hidden in entry tray.
        app.tabBars.buttons["Settings"].tap()
        app.buttons["settings.categories"].tap()

        let apparelGroup = app.buttons["categories.group.Apparel"]
        XCTAssertTrue(apparelGroup.waitForExistence(timeout: 3))
        apparelGroup.tap()
        setToggle(app.switches["categories.enabledToggle"], on: false)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(apparelGroup.waitForExistence(timeout: 3))
        XCTAssertTrue(apparelGroup.label.contains("Hidden"), apparelGroup.label)

        let foodGroup = app.buttons["categories.group.Food"]
        XCTAssertTrue(foodGroup.waitForExistence(timeout: 3))
        foodGroup.tap()

        let breakfast = app.buttons["categories.child.Breakfast"]
        XCTAssertTrue(breakfast.waitForExistence(timeout: 3))
        breakfast.swipeLeft()
        let hideButton = app.buttons["Hide"]
        XCTAssertTrue(hideButton.waitForExistence(timeout: 3))
        hideButton.tap()
        XCTAssertTrue(hideButton.waitForNonExistence(timeout: 3))
        XCTAssertTrue(breakfast.label.contains("Hidden"), breakfast.label)

        app.tabBars.buttons["Home"].tap()
        app.buttons["home.add"].tap()
        app.buttons["tray.field.category"].tap()
        XCTAssertTrue(app.buttons["tray.category.Food"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["tray.category.Transportation"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tray.category.Apparel"].exists)
        app.buttons["tray.category.Food"].tap()
        XCTAssertTrue(app.buttons["tray.subcategory.Dinner"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["tray.subcategory.Breakfast"].exists)
        app.buttons["expense.cancel"].tap()

        // 3. Delete Food/Dinner with default categories.keepHistory ON -> preserves Food/Dinner on history.
        app.tabBars.buttons["Settings"].tap()
        let dinnerChild = app.buttons["categories.child.Dinner"]
        if !dinnerChild.exists {
            if app.buttons["settings.categories"].exists {
                app.buttons["settings.categories"].tap()
            }
            if app.buttons["categories.group.Food"].exists {
                app.buttons["categories.group.Food"].tap()
            }
        }
        XCTAssertTrue(dinnerChild.waitForExistence(timeout: 3))
        dinnerChild.swipeLeft()
        app.buttons["Delete"].tap()

        let keepHistory = app.switches["categories.keepHistory"]
        XCTAssertTrue(keepHistory.waitForExistence(timeout: 3))
        XCTAssertEqual(keepHistory.value as? String, "1")
        app.buttons["categories.confirmDelete"].tap()
        XCTAssertTrue(dinnerChild.waitForNonExistence(timeout: 3))

        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(firstRow.waitForExistence(timeout: 3))
        firstRow.tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Food/Dinner")).firstMatch.waitForExistence(timeout: 3)
        )
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 4. Record Food/Lunch and delete it with categories.keepHistory OFF -> reassigns to Food.
        app.buttons["home.add"].tap()
        enterDigits("1500")
        app.buttons["calc.key.ok"].tap()
        app.buttons["tray.account.Wallet"].tap()
        app.buttons["tray.category.Food"].tap()
        app.buttons["tray.subcategory.Lunch"].tap()
        app.buttons["expense.save"].tap()

        app.tabBars.buttons["Settings"].tap()
        let lunchChild = app.buttons["categories.child.Lunch"]
        XCTAssertTrue(lunchChild.waitForExistence(timeout: 3))
        lunchChild.swipeLeft()
        app.buttons["Delete"].tap()

        setToggle(app.switches["categories.keepHistory"], on: false)
        XCTAssertTrue(app.buttons["categories.replacement"].waitForExistence(timeout: 3))
        app.buttons["categories.confirmDelete"].tap()
        XCTAssertTrue(lunchChild.waitForNonExistence(timeout: 3))

        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(firstRow.waitForExistence(timeout: 3))
        firstRow.tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label == %@", "Category, Food")).firstMatch.waitForExistence(timeout: 3)
        )
    }
}

extension FinanceUITests {
    func testV6CurrencyFXSettingsAutoSyncDefaultsAndPinnedRates() {
        launch()
        app.tabBars.buttons["Settings"].tap()
        let currencies = app.buttons["settings.currencies"]
        XCTAssertTrue(currencies.waitForExistence(timeout: 3))
        currencies.tap()

        let fxMode = app.buttons["settings.fxMode"]
        XCTAssertTrue(fxMode.waitForExistence(timeout: 3))
        XCTAssertTrue(fxMode.label.contains("Transaction date rate"), fxMode.label)
        choose("settings.fxMode", "Current rate")
        XCTAssertTrue(fxMode.label.contains("Current rate"), fxMode.label)
        choose("settings.fxMode", "Transaction date rate")
        XCTAssertTrue(fxMode.label.contains("Transaction date rate"), fxMode.label)

        let autoSync = app.buttons["settings.fxAutoSync"]
        XCTAssertTrue(autoSync.waitForExistence(timeout: 3))
        XCTAssertTrue(autoSync.label.contains("Off"), autoSync.label)
        XCTAssertTrue(app.buttons["settings.fxUpdateNow"].waitForExistence(timeout: 3))

        let sgdRate = app.buttons["settings.rate.SGD"]
        reveal(sgdRate)
        XCTAssertTrue(sgdRate.waitForExistence(timeout: 3))
        sgdRate.tap()

        let rateInput = app.textFields["settings.rate.input"]
        XCTAssertTrue(rateInput.waitForExistence(timeout: 3))
        field("settings.rate.input", "1.35", replacing: true)
        app.buttons["settings.rate.save"].tap()

        reveal(sgdRate)
        XCTAssertTrue(sgdRate.waitForExistence(timeout: 3))
        XCTAssertTrue(sgdRate.label.contains("Pinned"), sgdRate.label)
        XCTAssertTrue(sgdRate.label.contains("1.35"), sgdRate.label)

        sgdRate.tap()
        let resetButton = app.buttons["settings.rate.reset"]
        XCTAssertTrue(resetButton.waitForExistence(timeout: 3))
        resetButton.tap()
        reveal(sgdRate)
        XCTAssertTrue(sgdRate.waitForExistence(timeout: 3))
        XCTAssertFalse(sgdRate.label.contains("Pinned"), sgdRate.label)
    }

    func testV6AutoBackupsSafetySnapshotRecoveryAndAuditLogPrivacy() {
        launch()

        // 1. Create a $100.00 Dinner expense and verify Change History on PurchaseDetailView.
        startDinner()
        app.buttons["expense.save"].tap()
        let firstRow = app.buttons["home.expense.0"]
        XCTAssertTrue(firstRow.waitForExistence(timeout: 4))
        firstRow.tap()

        let historyDisclosure = app.buttons["detail.history"]
        reveal(historyDisclosure, maxSwipes: 5)
        XCTAssertTrue(historyDisclosure.waitForExistence(timeout: 3))
        historyDisclosure.tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Transaction created")).firstMatch.waitForExistence(timeout: 3)
        )
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 2. Open Auto Backups, verify defaults, and create a manual snapshot.
        app.tabBars.buttons["Settings"].tap()
        let autoBackupsRow = app.buttons["settings.autoBackups"]
        reveal(autoBackupsRow, maxSwipes: 4)
        XCTAssertTrue(autoBackupsRow.waitForExistence(timeout: 3))
        autoBackupsRow.tap()

        XCTAssertTrue(app.buttons["settings.autoBackups.frequency"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["settings.autoBackups.retention"].waitForExistence(timeout: 3))
        let mirrorToggle = app.switches["settings.autoBackups.mirrorToFiles"]
        XCTAssertTrue(mirrorToggle.waitForExistence(timeout: 3))
        XCTAssertEqual(mirrorToggle.value as? String, "0")

        app.buttons["autoBackups.backupNow"].tap()
        let firstSnapshot = app.buttons["autoBackups.snapshot.0"]
        reveal(firstSnapshot)
        XCTAssertTrue(firstSnapshot.waitForExistence(timeout: 4))
        XCTAssertTrue(firstSnapshot.label.contains("Manual snapshot"), firstSnapshot.label)

        // 3. Clear transactions (writes mandatory "Before clear" safety snapshot), then restore from it.
        app.navigationBars.buttons.element(boundBy: 0).tap()
        let clear = app.buttons["settings.clearTransactions"]
        reveal(clear, maxSwipes: 4)
        clear.tap()
        app.alerts.buttons["settings.clearTransactionsConfirm"].firstMatch.tap()

        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["No transactions this month"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")

        app.tabBars.buttons["Settings"].tap()
        reveal(autoBackupsRow, maxSwipes: 4)
        autoBackupsRow.tap()

        let safetySnapshot = app.buttons["autoBackups.snapshot.0"]
        reveal(safetySnapshot)
        XCTAssertTrue(safetySnapshot.waitForExistence(timeout: 4))
        XCTAssertTrue(safetySnapshot.label.contains("Before clear"), safetySnapshot.label)
        safetySnapshot.tap()
        let confirmRestore = app.alerts.buttons["autoBackups.restoreConfirm"].firstMatch
        XCTAssertTrue(confirmRestore.waitForExistence(timeout: 3))
        confirmRestore.tap()
        let okButton = app.alerts.buttons["OK"].firstMatch
        XCTAssertTrue(okButton.waitForExistence(timeout: 4))
        okButton.tap()

        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$100.00")
        XCTAssertTrue(app.buttons["home.expense.0"].waitForExistence(timeout: 3))

        // 4. Inspect Audit Log entries, filter by Backups, and verify Hide balances masks amounts.
        app.tabBars.buttons["Settings"].tap()
        let auditLogRow = app.buttons["settings.auditLog"]
        if !auditLogRow.exists {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        reveal(auditLogRow, maxSwipes: 4)
        XCTAssertTrue(auditLogRow.waitForExistence(timeout: 3))
        auditLogRow.tap()

        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Backup restored")).firstMatch.waitForExistence(timeout: 3)
        )
        let backupsFilter = app.buttons["auditLog.filter.Backups"]
        XCTAssertTrue(backupsFilter.waitForExistence(timeout: 3))
        backupsFilter.tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Backup restored")).firstMatch.waitForExistence(timeout: 3)
        )

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let hideBalances = app.switches["settings.hideBalances"]
        reveal(hideBalances, maxSwipes: 4, up: false)
        setToggle(hideBalances, on: true)

        reveal(auditLogRow, maxSwipes: 4)
        auditLogRow.tap()
        let txnsFilter = app.buttons["auditLog.filter.Transactions"]
        XCTAssertTrue(txnsFilter.waitForExistence(timeout: 3))
        txnsFilter.tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Transaction created")).firstMatch.waitForExistence(timeout: 3)
        )
        XCTAssertEqual(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "$100.00")).count,
            0
        )
    }

    func testV6LoanSyncDatedAdjustmentAndNormalAccountSimplicity() {
        launch()
        app.tabBars.buttons["Accounts"].tap()

        // 1. Normal accounts must stay simple: no Sync Balance or Reconcile controls.
        let bankRow = app.buttons["accounts.Bank"]
        reveal(bankRow)
        XCTAssertTrue(bankRow.waitForExistence(timeout: 3))
        bankRow.tap()
        XCTAssertTrue(app.buttons["account.hero"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["loan.syncBalance"].exists)
        XCTAssertEqual(
            app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Reconcile")).count,
            0
        )
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // 2. Loan Sync Balance posts a dated adjustment visible in Loan AccountActivity without affecting Home spending.
        app.buttons["accounts.add"].tap()
        field("account.name", "Car Loan")
        choose("account.type", "Loan")
        calcAmount("account.opening", "1000000")
        app.buttons["account.save"].tap()

        let carLoan = app.buttons["accounts.Car Loan"]
        reveal(carLoan, maxSwipes: 5)
        XCTAssertTrue(carLoan.waitForExistence(timeout: 4))
        carLoan.tap()

        let syncButton = app.buttons["loan.syncBalance"]
        reveal(syncButton)
        XCTAssertTrue(syncButton.waitForExistence(timeout: 3))
        syncButton.tap()
        XCTAssertTrue(app.staticTexts["loan.sync.amount"].waitForExistence(timeout: 3))
        app.buttons["calc.key.clear"].tap()
        enterDigits("985000")
        app.buttons["loan.sync.save"].tap()

        let hero = app.buttons["account.hero"]
        reveal(hero, up: false)
        XCTAssertTrue(hero.waitForExistence(timeout: 4))
        XCTAssertTrue(hero.label.contains("$9,850.00"), hero.label)

        let syncActivity = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Loan balance sync")).firstMatch
        reveal(syncActivity, maxSwipes: 4)
        XCTAssertTrue(syncActivity.waitForExistence(timeout: 3))

        app.tabBars.buttons["Home"].tap()
        XCTAssertTrue(app.staticTexts["home.spent"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.staticTexts["home.spent"].label, "$0.00")
    }
}
