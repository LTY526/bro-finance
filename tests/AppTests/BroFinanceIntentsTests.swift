import Application
import Domain
import Foundation
import Infrastructure
import Testing
@testable import BroFinance

private func makeTempLedgerURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("bro-finance-shortcuts-\(UUID().uuidString).json")
}

@Test func shortcutAmountParserRoundsViaDecimalAndEnforcesBounds() {
    #expect(ShortcutAmountParser.parseCents(12.34) == 1_234)
    #expect(ShortcutAmountParser.parseCents(12.345) == 1_235)
    #expect(ShortcutAmountParser.parseCents(0.01) == 1)
    #expect(ShortcutAmountParser.parseCents(0.005) == 1)
    #expect(ShortcutAmountParser.parseCents(10_000_000_000.0) == Ledger.maxMoneyCents)

    // Invalid inputs rejected
    #expect(ShortcutAmountParser.parseCents(0) == nil)
    #expect(ShortcutAmountParser.parseCents(-5.25) == nil)
    #expect(ShortcutAmountParser.parseCents(0.001) == nil)
    #expect(ShortcutAmountParser.parseCents(.nan) == nil)
    #expect(ShortcutAmountParser.parseCents(.infinity) == nil)
    #expect(ShortcutAmountParser.parseCents(-.infinity) == nil)
    #expect(ShortcutAmountParser.parseCents(10_000_000_000.01) == nil)
    #expect(ShortcutAmountParser.parseCents(1e300) == nil)
}

@Test func logTransactionIntentResolvesExplicitDefaultAndAskEachTime() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let wallet = Account(name: "Wallet", kind: .wallet)
    let hidden = Account(name: "Hidden", kind: .cash, displayAtShortcut: false)

    // Ask Each Time (defaultShortcutAccountID == nil) -> .needsRequest
    let askLedger = Ledger(accounts: [bank, wallet, hidden])
    #expect(LogTransactionIntent.resolveAccount(explicit: nil, in: askLedger) == .needsRequest)
    #expect(LogTransactionIntent.resolveAccount(explicit: wallet.id, in: askLedger) == .resolved(wallet))
    #expect(LogTransactionIntent.resolveAccount(explicit: hidden.id, in: askLedger) == .notFound)

    // Default configured -> auto-resolves default, while explicit overrides default
    let defaultLedger = Ledger(accounts: [bank, wallet, hidden], defaultShortcutAccountID: bank.id)
    #expect(LogTransactionIntent.resolveAccount(explicit: nil, in: defaultLedger) == .resolved(bank))
    #expect(LogTransactionIntent.resolveAccount(explicit: wallet.id, in: defaultLedger) == .resolved(wallet))

    // Zero shortcut-visible accounts -> .noEligibleAccounts
    let noneLedger = Ledger(accounts: [hidden])
    #expect(LogTransactionIntent.resolveAccount(explicit: nil, in: noneLedger) == .noEligibleAccounts)
}

@MainActor @Test func logTransactionIntentCanonicalizesCategoryChecksOverspendAndMasksBalances() throws {
    let url = makeTempLedgerURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let bank = Account(name: "Bank", kind: .bank, openingBalance: 10_000)
    let goal = SavingsGoal(name: "Emergency", icon: "shield.fill", colorName: "teal", currencyCode: "USD", targetCents: 10_000)
    let session = try AppModel(
        store: LocalPurchaseStore(url: url),
        initial: Ledger(accounts: [bank], savingsGoals: [goal])
    )
    try session.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 7_000)

    let visiblePrivacy = ShortcutPrivacySettings(hideBalances: false, biometricLockEnabled: false)
    let hiddenPrivacy = ShortcutPrivacySettings(hideBalances: true, biometricLockEnabled: false)

    // Default uncategorized entry with empty note
    let first = try LogTransactionIntent.execute(
        amount: 12.50,
        accountID: bank.id,
        note: nil,
        category: nil,
        session: session,
        privacy: visiblePrivacy
    )
    #expect(first.purchase.category == Purchase.uncategorizedCategory)
    #expect(first.purchase.title == Purchase.uncategorizedCategory)
    #expect(first.purchase.tags == ["shortcut"])
    #expect(first.purchase.total == 1_250)
    #expect(first.dialog.contains("$12.50"))

    // Case-insensitive category canonicalization + hidden-balances dialog masking
    let second = try LogTransactionIntent.execute(
        amount: 5.00,
        accountID: bank.id,
        note: "Latte",
        category: "coffee",
        session: session,
        privacy: hiddenPrivacy
    )
    #expect(second.purchase.category == "Food/Coffee")
    #expect(second.purchase.title == "Latte")
    #expect(!second.dialog.contains("$5.00"))
    #expect(!second.dialog.contains("5.00"))

    // Remaining available balance is $100 - $70 reserved - $17.50 spent = $12.50
    // Trying to log $20.00 breaches reserved <= max(0, balance) and MUST be rejected
    #expect {
        try LogTransactionIntent.execute(
            amount: 20.00,
            accountID: bank.id,
            note: "Too big",
            category: "food",
            session: session,
            privacy: hiddenPrivacy
        )
    } throws: { error in
        guard let intentError = error as? ShortcutIntentError,
              case .exceedsAvailableBalance(_, _, _, let hideBalances) = intentError else {
            return false
        }
        // Zero raw numbers leaked when hideBalances == true
        return hideBalances && !intentError.message.contains("$")
    }
    #expect(session.ledger.purchases.count == 2)
}

@MainActor @Test func getAccountBalanceIntentEnforcesV2D01OptionAAndIncludesInvestmentValuations() throws {
    let url = makeTempLedgerURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let bank = Account(name: "Bank", kind: .bank, openingBalance: 25_000)
    let invest = Account(name: "VOO", kind: .investment, openingBalance: 100_000)
    let valuation = InvestmentValuation(accountID: invest.id, valueCents: 115_500, date: .now)
    let session = try AppModel(
        store: LocalPurchaseStore(url: url),
        initial: Ledger(accounts: [bank, invest], investmentValuations: [valuation])
    )

    // Biometric lock enabled -> throws privacy-safe error, returning NO numeric value
    #expect(throws: ShortcutIntentError.biometricLockActive) {
        try GetAccountBalanceIntent.execute(
            accountID: bank.id,
            session: session,
            privacy: ShortcutPrivacySettings(hideBalances: false, biometricLockEnabled: true)
        )
    }

    // Hide balances enabled -> throws privacy-safe error, returning NO numeric value
    #expect(throws: ShortcutIntentError.balancesHidden) {
        try GetAccountBalanceIntent.execute(
            accountID: bank.id,
            session: session,
            privacy: ShortcutPrivacySettings(hideBalances: true, biometricLockEnabled: false)
        )
    }

    // Unlocked & visible -> returns exact balance including investment valuation gains
    let visible = ShortcutPrivacySettings(hideBalances: false, biometricLockEnabled: false)
    let bankResult = try GetAccountBalanceIntent.execute(accountID: bank.id, session: session, privacy: visible)
    #expect(bankResult.value == 250.0)
    #expect(bankResult.dialog.contains("$250.00"))

    let investResult = try GetAccountBalanceIntent.execute(accountID: invest.id, session: session, privacy: visible)
    #expect(investResult.value == 1155.0)
    #expect(investResult.dialog.contains("$1,155.00"))
}

@MainActor @Test func contributeToSavingsGoalIntentEnforcesLiquidCurrencyDefaultGuardAndPrivacy() throws {
    let url = makeTempLedgerURL()
    defer { try? FileManager.default.removeItem(at: url) }

    let usdBank = Account(name: "USD Bank", kind: .bank, openingBalance: 50_000, currencyCode: "USD")
    let usdCard = Account(name: "USD Card", kind: .creditCard, openingBalance: 0, currencyCode: "USD")
    let sgdBank = Account(name: "SGD Bank", kind: .bank, openingBalance: 50_000, currencyCode: "SGD")
    let usdGoal = SavingsGoal(name: "Trip", icon: "airplane", colorName: "blue", currencyCode: "USD", targetCents: 100_000)

    // Default is a Credit Card (non-liquid) -> must NOT auto-fill, returns .needsRequest
    let cardDefaultLedger = Ledger(
        accounts: [usdBank, usdCard, sgdBank],
        savingsGoals: [usdGoal],
        defaultShortcutAccountID: usdCard.id
    )
    #expect(
        ContributeToSavingsGoalIntent.resolveAccount(explicit: nil, for: usdGoal, in: cardDefaultLedger)
            == .needsRequest
    )

    // Default is a different currency (SGD) -> must NOT auto-fill, returns .needsRequest
    let sgdDefaultLedger = Ledger(
        accounts: [usdBank, usdCard, sgdBank],
        savingsGoals: [usdGoal],
        defaultShortcutAccountID: sgdBank.id
    )
    #expect(
        ContributeToSavingsGoalIntent.resolveAccount(explicit: nil, for: usdGoal, in: sgdDefaultLedger)
            == .needsRequest
    )

    // Default is active, displayAtShortcut, liquid, AND same currency -> auto-fills cleanly
    let validDefaultLedger = Ledger(
        accounts: [usdBank, usdCard, sgdBank],
        savingsGoals: [usdGoal],
        defaultShortcutAccountID: usdBank.id
    )
    #expect(
        ContributeToSavingsGoalIntent.resolveAccount(explicit: nil, for: usdGoal, in: validDefaultLedger)
            == .resolved(usdBank)
    )

    // Execution validates available balance and masks confirmation dialog under hideBalances
    let session = try AppModel(store: LocalPurchaseStore(url: url), initial: validDefaultLedger)
    let hiddenPrivacy = ShortcutPrivacySettings(hideBalances: true, biometricLockEnabled: false)
    let result = try ContributeToSavingsGoalIntent.execute(
        goalID: usdGoal.id,
        amount: 120.00,
        accountID: usdBank.id,
        note: "Monthly save",
        session: session,
        privacy: hiddenPrivacy
    )
    #expect(result.event.amount == 12_000)
    #expect(session.ledger.reservedAmount(for: usdBank.id) == 12_000)
    #expect(!result.dialog.contains("$120.00"))
    #expect(!result.dialog.contains("120"))

    // Oversubscribing available balance throws with zero raw numbers leaked when hidden
    #expect {
        try ContributeToSavingsGoalIntent.execute(
            goalID: usdGoal.id,
            amount: 400.00,
            accountID: usdBank.id,
            note: nil,
            session: session,
            privacy: hiddenPrivacy
        )
    } throws: { error in
        guard let intentError = error as? ShortcutIntentError,
              case .insufficientAvailableForGoal(_, _, let hideBalances) = intentError else {
            return false
        }
        return hideBalances && !intentError.message.contains("$")
    }
}

@MainActor @Test func openAddTransactionIntentPopulatesBridgeAndRejectsInvalidAmount() throws {
    let bridge = ShortcutNavigationBridge()
    let accountID = UUID()
    try OpenAddTransactionIntent.execute(amount: 18.75, note: "  Taxi ", accountID: accountID, bridge: bridge)
    let payload = try #require(bridge.pendingAddTransaction)
    #expect(payload.amountCents == 1_875)
    #expect(payload.note == "Taxi")
    #expect(payload.accountID == accountID)

    #expect(throws: ShortcutIntentError.invalidAmount) {
        try OpenAddTransactionIntent.execute(amount: -10, note: nil, accountID: nil, bridge: bridge)
    }
}

@MainActor @Test func fileProtectionErrorsMapToDeviceLocked() {
    let readDenied = CocoaError(.fileReadNoPermission)
    #expect(ShortcutIntentError.mapStorageError(readDenied) == .deviceLocked)
    #expect(ShortcutIntentError.deviceLocked.message == "Unlock your iPhone to access bro-finance.")

    let posixEperm = NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
    #expect(ShortcutIntentError.mapStorageError(posixEperm) == .deviceLocked)

    let wrapped = NSError(domain: "Test", code: 1, userInfo: [NSUnderlyingErrorKey: posixEperm])
    #expect(ShortcutIntentError.mapStorageError(wrapped) == .deviceLocked)

    #expect(throws: ShortcutIntentError.deviceLocked) {
        try ShortcutDataAccess.ensureProtectedDataAvailable { false }
    }
}

@MainActor @Test func backgroundShortcutWriteReloadsCleanlyBeforeAutoPostSchedules() throws {
    let url = makeTempLedgerURL()
    defer { try? FileManager.default.removeItem(at: url) }

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    let dueDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 9)))

    let bank = Account(name: "Bank", kind: .bank, openingBalance: 100_000)
    let schedule = RecurringSchedule(
        kind: .expense,
        title: "Subscription",
        category: "Bills/Internet",
        accountID: bank.id,
        amount: 1_000,
        anchorDay: 1,
        nextDueDate: dueDate,
        autoPost: true
    )

    // Foreground app session opens ledger.json
    let foreground = try AppModel(
        store: LocalPurchaseStore(url: url),
        initial: Ledger(accounts: [bank], schedules: [schedule])
    )

    // Simulate background Shortcut opening a separate LocalPurchaseStore on the same URL and writing
    let background = try AppModel(store: LocalPurchaseStore(url: url))
    let visible = ShortcutPrivacySettings(hideBalances: false, biometricLockEnabled: false)
    _ = try LogTransactionIntent.execute(
        amount: 9.99,
        accountID: bank.id,
        note: "Quick snack",
        category: nil,
        date: dueDate,
        session: background,
        privacy: visible
    )

    // Foreground reloads strictly before processAutoPostSchedules -> zero LedgerFileError.changed!
    try foreground.reload()
    let posted = try foreground.processAutoPostSchedules(asOf: dueDate, calendar: calendar)
    #expect(posted.count == 1)
    #expect(foreground.ledger.purchases.count == 2)
    #expect(foreground.ledger.purchases.contains { $0.category == Purchase.uncategorizedCategory && $0.total == 999 })
    #expect(foreground.ledger.purchases.contains { $0.title == "Subscription" && $0.total == 1_000 })
}

@Test func uncategorizedIconAndScheduleSanitizationWorkCleanly() {
    let ledger = Ledger()
    #expect(CategoryCatalog.icon(for: Purchase.uncategorizedCategory, in: ledger, kind: .expense) == "questionmark.circle")
    #expect(CategoryCatalog.icon(for: "uncategorized", in: ledger, kind: .expense) == "questionmark.circle")

    let sanitizedExpense = ScheduleEditorSheet.sanitizedCategory(Purchase.uncategorizedCategory, kind: .expense, in: ledger)
    #expect(!Purchase.isUncategorizedCategory(sanitizedExpense))
    #expect(sanitizedExpense == "Food")

    let sanitizedIncome = ScheduleEditorSheet.sanitizedCategory(Purchase.uncategorizedCategory, kind: .income, in: ledger)
    #expect(!Purchase.isUncategorizedCategory(sanitizedIncome))
    #expect(sanitizedIncome == "Salary")
}

@MainActor
@Test func biometricLockMasksAccountBalancesInWriteIntentErrors() throws {
    let bank = Account(name: "Bank", kind: .bank, openingBalance: 10_000, displayAtShortcut: true)
    let session = try AppModel(store: LocalPurchaseStore(url: makeTempLedgerURL()), initial: Ledger(accounts: [bank]))
    let goal = SavingsGoal(name: "Trip", targetCents: 20_000)
    try session.saveSavingsGoal(goal)
    try session.topUpSavingsGoal(goalID: goal.id, accountID: bank.id, amount: 7_000)
    let lockedOnly = ShortcutPrivacySettings(hideBalances: false, biometricLockEnabled: true)

    do {
        _ = try LogTransactionIntent.execute(
            amount: 50,
            accountID: bank.id,
            note: "Overspend",
            category: nil,
            date: .now,
            session: session,
            privacy: lockedOnly
        )
        Issue.record("Expected overspend error")
    } catch let error as ShortcutIntentError {
        let message = String(localized: error.localizedStringResource)
        #expect(!message.contains("30.00"))
        #expect(!message.contains("70.00"))
    }

    do {
        _ = try ContributeToSavingsGoalIntent.execute(
            goalID: goal.id,
            amount: 50,
            accountID: bank.id,
            note: nil,
            date: .now,
            session: session,
            privacy: lockedOnly
        )
        Issue.record("Expected insufficient available balance error")
    } catch let error as ShortcutIntentError {
        let message = String(localized: error.localizedStringResource)
        #expect(!message.contains("30.00"))
    }
}
