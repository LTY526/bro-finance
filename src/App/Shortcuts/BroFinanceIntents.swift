import AppIntents
import Application
import Domain
import Foundation
import Observation
import UIKit

// MARK: - Navigation Bridge

struct ShortcutAddTransactionPayload: Identifiable, Equatable, Sendable {
    let id = UUID()
    let amountCents: Int64?
    let note: String?
    let accountID: UUID?
}

@MainActor
@Observable
final class ShortcutNavigationBridge {
    static let shared = ShortcutNavigationBridge()
    var pendingAddTransaction: ShortcutAddTransactionPayload?

    init() {}

    func requestAddTransaction(amountCents: Int64? = nil, note: String? = nil, accountID: UUID? = nil) {
        pendingAddTransaction = ShortcutAddTransactionPayload(
            amountCents: amountCents,
            note: note,
            accountID: accountID
        )
    }

    func clearPendingAddTransaction() {
        pendingAddTransaction = nil
    }
}

// MARK: - Errors & File Protection

enum ShortcutIntentError: Error, LocalizedError, CustomLocalizedStringResourceConvertible, Equatable, Sendable {
    case deviceLocked
    case biometricLockActive
    case balancesHidden
    case invalidAmount
    case noShortcutAccounts
    case accountNotFound
    case accountNotEligibleForGoal(accountName: String, goalCurrency: String)
    case noEligibleAccountsForGoal(goalCurrency: String)
    case goalNotFound
    case exceedsAvailableBalance(accountName: String, available: String, reserved: String, hideBalances: Bool)
    case insufficientAvailableForGoal(accountName: String, available: String, hideBalances: Bool)
    case storageFailure(String)

    var message: String {
        switch self {
        case .deviceLocked:
            "Unlock your iPhone to access bro-finance."
        case .biometricLockActive:
            "Unlock bro-finance to check account balances."
        case .balancesHidden:
            "Balance hidden while Hide balances is enabled."
        case .invalidAmount:
            "Enter a positive amount up to the supported limit."
        case .noShortcutAccounts:
            "No active accounts are enabled for Shortcuts. Enable one in Settings → Shortcuts."
        case .accountNotFound:
            "That account is no longer available in Shortcuts."
        case .accountNotEligibleForGoal(let accountName, let goalCurrency):
            "\(accountName) can’t fund this savings goal. Choose an active liquid account in \(goalCurrency)."
        case .noEligibleAccountsForGoal(let goalCurrency):
            "No active liquid \(goalCurrency) accounts are enabled for Shortcuts."
        case .goalNotFound:
            "That savings goal is no longer active."
        case .exceedsAvailableBalance(let accountName, let available, let reserved, let hideBalances):
            if hideBalances {
                "That expense would use funds reserved for your savings goals in \(accountName). Open bro-finance to release a pot first."
            } else {
                "That expense exceeds \(accountName)’s available balance (\(available); \(reserved) reserved in savings goals). Open bro-finance to release a pot first."
            }
        case .insufficientAvailableForGoal(let accountName, let available, let hideBalances):
            if hideBalances {
                "Not enough available balance in \(accountName) to fund this savings goal."
            } else {
                "Not enough available balance in \(accountName) (\(available) available)."
            }
        case .storageFailure(let detail):
            detail
        }
    }

    var errorDescription: String? { message }

    var localizedStringResource: LocalizedStringResource {
        LocalizedStringResource(stringLiteral: message)
    }

    static func mapStorageError(_ error: any Error) -> Self {
        if let shortcutError = error as? Self {
            return shortcutError
        }
        if isFileProtectionError(error) {
            return .deviceLocked
        }
        return .storageFailure(error.localizedDescription)
    }

    private static func isFileProtectionError(_ error: any Error) -> Bool {
        if let cocoa = error as? CocoaError,
           cocoa.code == .fileReadNoPermission || cocoa.code == .fileWriteNoPermission {
            return true
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == CocoaError.fileReadNoPermission.rawValue
            || nsError.code == CocoaError.fileWriteNoPermission.rawValue {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain,
           nsError.code == Int(EPERM) || nsError.code == Int(EACCES) {
            return true
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return isFileProtectionError(underlying)
        }
        return false
    }
}

// MARK: - Amount Parsing

enum ShortcutAmountParser {
    static func parseCents(_ amount: Double) -> Int64? {
        guard amount.isFinite, amount > 0 else { return nil }
        let maxMajor = Double(Ledger.maxMoneyCents) / 100.0
        guard amount <= maxMajor + 1.0 else { return nil }

        let decimal: Decimal
        if let exact = Decimal(string: String(amount), locale: Locale(identifier: "en_US_POSIX")), !exact.isNaN {
            decimal = exact
        } else {
            decimal = Decimal(amount)
        }

        var scaled = decimal * Decimal(100)
        guard !scaled.isNaN else { return nil }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)

        guard !rounded.isNaN,
              rounded >= Decimal(1),
              rounded <= Decimal(Ledger.maxMoneyCents),
              let cents = Int64(rounded.description),
              (1...Ledger.maxMoneyCents).contains(cents) else {
            return nil
        }
        return cents
    }

    static func majorValue(fromCents cents: Int64) -> Double {
        let decimal = Decimal(cents) / Decimal(100)
        return NSDecimalNumber(decimal: decimal).doubleValue
    }
}

// MARK: - Store & Protected Data Access

@MainActor
enum ShortcutDataAccess {
    static func ensureProtectedDataAvailable(
        check: () -> Bool = { UIApplication.shared.isProtectedDataAvailable }
    ) throws {
        guard check() else {
            throw ShortcutIntentError.deviceLocked
        }
    }

    static func loadLedger(
        protectedDataAvailable: () -> Bool = { UIApplication.shared.isProtectedDataAvailable }
    ) throws -> Ledger {
        try ensureProtectedDataAvailable(check: protectedDataAvailable)
        do {
            let (session, _) = try AppSessionRegistry.resolveSession()
            return session.ledger
        } catch {
            throw ShortcutIntentError.mapStorageError(error)
        }
    }

    static func withSession<Result>(
        protectedDataAvailable: () -> Bool = { UIApplication.shared.isProtectedDataAvailable },
        _ work: (AppModel, ShortcutPrivacySettings) throws -> Result
    ) throws -> Result {
        try ensureProtectedDataAvailable(check: protectedDataAvailable)
        let privacy = AppSessionRegistry.currentPrivacySettings()
        do {
            let (session, _) = try AppSessionRegistry.resolveSession()
            return try work(session, privacy)
        } catch {
            throw ShortcutIntentError.mapStorageError(error)
        }
    }
}

// MARK: - Resolution Enums

enum ShortcutAccountResolution: Equatable, Sendable {
    case resolved(Account)
    case needsRequest
    case noEligibleAccounts
    case notFound
}

enum ShortcutGoalAccountResolution: Equatable, Sendable {
    case resolved(Account)
    case needsRequest
    case ineligible(accountName: String, goalCurrency: String)
    case noEligibleAccounts(goalCurrency: String)
    case notFound
}

// MARK: - App Entities & Queries

struct AccountShortcutEntity: AppEntity, Identifiable, Equatable, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Account")
    }

    static var defaultQuery: AccountShortcutEntityQuery { AccountShortcutEntityQuery() }

    let id: UUID
    let name: String
    let currencyCode: String
    let kindTitle: String
    let iconName: String

    init(account: Account) {
        self.id = account.id
        self.name = account.name
        self.currencyCode = account.currencyCode
        self.kindTitle = account.kind.title
        self.iconName = account.kind.icon
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(currencyCode) · \(kindTitle)",
            image: .init(systemName: iconName)
        )
    }
}

/// Intentionally omits `defaultResult()` so Shortcuts never auto-selects an account when `Ask Each Time` is configured.
struct AccountShortcutEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [AccountShortcutEntity] {
        let idSet = Set(identifiers)
        return try await MainActor.run {
            let ledger = try ShortcutDataAccess.loadLedger()
            return ledger.shortcutVisibleAccounts
                .filter { idSet.contains($0.id) }
                .map(AccountShortcutEntity.init(account:))
        }
    }

    func suggestedEntities() async throws -> [AccountShortcutEntity] {
        try await MainActor.run {
            let ledger = try ShortcutDataAccess.loadLedger()
            return ledger.shortcutVisibleAccounts.map(AccountShortcutEntity.init(account:))
        }
    }
}

struct SavingsGoalShortcutEntity: AppEntity, Identifiable, Equatable, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Savings Goal")
    }

    static var defaultQuery: SavingsGoalShortcutEntityQuery { SavingsGoalShortcutEntityQuery() }

    let id: UUID
    let name: String
    let currencyCode: String
    let iconName: String

    init(goal: SavingsGoal) {
        self.id = goal.id
        self.name = goal.name
        self.currencyCode = goal.currencyCode
        self.iconName = goal.icon
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(currencyCode)",
            image: .init(systemName: iconName)
        )
    }
}

struct SavingsGoalShortcutEntityQuery: EntityQuery {
    func entities(for identifiers: [UUID]) async throws -> [SavingsGoalShortcutEntity] {
        let idSet = Set(identifiers)
        return try await MainActor.run {
            let ledger = try ShortcutDataAccess.loadLedger()
            return ledger.activeSavingsGoals
                .filter { idSet.contains($0.id) }
                .map(SavingsGoalShortcutEntity.init(goal:))
        }
    }

    func suggestedEntities() async throws -> [SavingsGoalShortcutEntity] {
        try await MainActor.run {
            let ledger = try ShortcutDataAccess.loadLedger()
            return ledger.activeSavingsGoals.map(SavingsGoalShortcutEntity.init(goal:))
        }
    }
}

// MARK: - 1. Log Transaction Intent

struct LogTransactionIntent: AppIntent {
    static var title: LocalizedStringResource { "Log Transaction" }

    static var description: IntentDescription {
        IntentDescription(
            "Log an expense in the background as Uncategorized or with an optional category.",
            categoryName: "Transactions"
        )
    }

    static var openAppWhenRun: Bool { false }

    @Parameter(
        title: "Amount",
        requestValueDialog: IntentDialog("How much did you spend?")
    )
    var amount: Double

    @Parameter(title: "Account")
    var account: AccountShortcutEntity?

    @Parameter(title: "Note")
    var note: String?

    @Parameter(title: "Category")
    var category: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$amount) expense") {
            \.$account
            \.$note
            \.$category
        }
    }

    init() {}

    init(amount: Double, account: AccountShortcutEntity? = nil, note: String? = nil, category: String? = nil) {
        self.amount = amount
        self.account = account
        self.note = note
        self.category = category
    }

    static func resolveAccount(explicit explicitID: UUID?, in ledger: Ledger) -> ShortcutAccountResolution {
        let visible = ledger.shortcutVisibleAccounts
        if let explicitID {
            if let match = visible.first(where: { $0.id == explicitID }) {
                return .resolved(match)
            }
            return .notFound
        }
        guard !visible.isEmpty else { return .noEligibleAccounts }
        if let defaultID = ledger.defaultShortcutAccountID,
           let match = visible.first(where: { $0.id == defaultID }) {
            return .resolved(match)
        }
        return .needsRequest
    }

    @MainActor
    static func execute(
        amount: Double,
        accountID: UUID,
        note: String?,
        category: String?,
        date: Date = .now,
        session: AppModel,
        privacy: ShortcutPrivacySettings
    ) throws -> (purchase: Purchase, dialog: String) {
        guard let cents = ShortcutAmountParser.parseCents(amount) else {
            throw ShortcutIntentError.invalidAmount
        }
        guard let targetAccount = session.ledger.shortcutVisibleAccounts.first(where: { $0.id == accountID }) else {
            throw ShortcutIntentError.accountNotFound
        }

        let resolvedCategory = session.ledger.canonicalCategory(for: category, kind: .expense)
        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedTitle = trimmedNote.isEmpty ? resolvedCategory : trimmedNote

        let purchase = Purchase(
            kind: .expense,
            title: resolvedTitle,
            category: resolvedCategory,
            accountID: targetAccount.id,
            total: cents,
            date: date,
            tags: ["shortcut"]
        )

        let shortfalls = session.ledger.overspendShortfalls(saving: purchase)
        if !shortfalls.isEmpty {
            let reserved = session.ledger.reservedAmount(for: targetAccount.id)
            let available = max(Int64(0), session.ledger.availableBalance(for: targetAccount.id))
            throw ShortcutIntentError.exceedsAvailableBalance(
                accountName: targetAccount.name,
                available: MoneyInput.display(available, currency: targetAccount.currencyCode),
                reserved: MoneyInput.display(reserved, currency: targetAccount.currencyCode),
                hideBalances: privacy.masksAccountBalances
            )
        }

        do {
            try session.savePurchase(purchase)
        } catch {
            throw ShortcutIntentError.mapStorageError(error)
        }

        let dialog: String
        if privacy.hideBalances {
            dialog = "Logged \(resolvedTitle) on \(targetAccount.name) (\(resolvedCategory))."
        } else {
            let formattedAmount = MoneyInput.display(cents, currency: targetAccount.currencyCode)
            dialog = "Logged \(formattedAmount) on \(targetAccount.name) (\(resolvedCategory))."
        }
        return (purchase, dialog)
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard ShortcutAmountParser.parseCents(amount) != nil else {
            throw ShortcutIntentError.invalidAmount
        }

        let resolution = try await MainActor.run {
            let ledger = try ShortcutDataAccess.loadLedger()
            return Self.resolveAccount(explicit: account?.id, in: ledger)
        }

        let targetAccountID: UUID
        switch resolution {
        case .resolved(let resolved):
            targetAccountID = resolved.id
        case .needsRequest:
            let chosen = try await $account.requestValue("Which account?")
            targetAccountID = chosen.id
        case .noEligibleAccounts:
            throw ShortcutIntentError.noShortcutAccounts
        case .notFound:
            throw ShortcutIntentError.accountNotFound
        }

        let dialogText = try await MainActor.run {
            try ShortcutDataAccess.withSession { session, privacy in
                try Self.execute(
                    amount: amount,
                    accountID: targetAccountID,
                    note: note,
                    category: category,
                    session: session,
                    privacy: privacy
                ).dialog
            }
        }

        return .result(dialog: IntentDialog(stringLiteral: dialogText))
    }
}

// MARK: - 2. Open Add Transaction Intent

struct OpenAddTransactionIntent: AppIntent {
    static var title: LocalizedStringResource { "Open Add Transaction" }

    static var description: IntentDescription {
        IntentDescription(
            "Open bro-finance directly to the Add Transaction sheet with optional prefilled details.",
            categoryName: "Transactions"
        )
    }

    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Amount")
    var amount: Double?

    @Parameter(title: "Note")
    var note: String?

    @Parameter(title: "Account")
    var account: AccountShortcutEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Open Add Transaction") {
            \.$amount
            \.$note
            \.$account
        }
    }

    init() {}

    init(amount: Double? = nil, note: String? = nil, account: AccountShortcutEntity? = nil) {
        self.amount = amount
        self.note = note
        self.account = account
    }

    @MainActor
    static func execute(
        amount: Double?,
        note: String?,
        accountID: UUID?,
        bridge: ShortcutNavigationBridge = .shared
    ) throws {
        var cents: Int64?
        if let amount {
            guard let parsed = ShortcutAmountParser.parseCents(amount) else {
                throw ShortcutIntentError.invalidAmount
            }
            cents = parsed
        }
        let cleanedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        bridge.requestAddTransaction(
            amountCents: cents,
            note: cleanedNote?.isEmpty == true ? nil : cleanedNote,
            accountID: accountID
        )
    }

    func perform() async throws -> some IntentResult {
        try await MainActor.run {
            try Self.execute(amount: amount, note: note, accountID: account?.id)
        }
        return .result()
    }
}

// MARK: - 3. Get Account Balance Intent

struct GetAccountBalanceIntent: AppIntent {
    static var title: LocalizedStringResource { "Get Account Balance" }

    static var description: IntentDescription {
        IntentDescription(
            "Get the current balance of an account enabled for Shortcuts. Blocked when Face ID lock or Hide balances is enabled.",
            categoryName: "Accounts"
        )
    }

    static var openAppWhenRun: Bool { false }

    @Parameter(title: "Account")
    var account: AccountShortcutEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Get balance of \(\.$account)")
    }

    init() {}

    init(account: AccountShortcutEntity? = nil) {
        self.account = account
    }

    /// Enforces locked `V2-D01` Option A strictly: zero numeric value returned whenever Face ID / Passcode lock
    /// or `Hide balances` is enabled.
    @MainActor
    static func execute(
        accountID: UUID,
        session: AppModel,
        privacy: ShortcutPrivacySettings
    ) throws -> (value: Double, dialog: String) {
        if privacy.biometricLockEnabled {
            throw ShortcutIntentError.biometricLockActive
        }
        if privacy.hideBalances {
            throw ShortcutIntentError.balancesHidden
        }
        guard let targetAccount = session.ledger.shortcutVisibleAccounts.first(where: { $0.id == accountID }) else {
            throw ShortcutIntentError.accountNotFound
        }

        let balanceCents = session.ledger.balance(for: targetAccount.id)
        let reservedCents = session.ledger.reservedAmount(for: targetAccount.id)
        let availableCents = session.ledger.availableBalance(for: targetAccount.id)

        let major = ShortcutAmountParser.majorValue(fromCents: balanceCents)
        let formattedBalance = MoneyInput.display(balanceCents, currency: targetAccount.currencyCode)
        let dialog: String
        if reservedCents > 0 {
            let formattedAvailable = MoneyInput.display(availableCents, currency: targetAccount.currencyCode)
            dialog = "\(targetAccount.name) balance is \(formattedBalance) (\(formattedAvailable) available)."
        } else {
            dialog = "\(targetAccount.name) balance is \(formattedBalance)."
        }
        return (major, dialog)
    }

    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        try await MainActor.run {
            let privacy = AppSessionRegistry.currentPrivacySettings()
            if privacy.biometricLockEnabled {
                throw ShortcutIntentError.biometricLockActive
            }
            if privacy.hideBalances {
                throw ShortcutIntentError.balancesHidden
            }
        }

        let targetAccountID: UUID
        if let account {
            targetAccountID = account.id
        } else {
            let hasVisibleAccounts = try await MainActor.run {
                let ledger = try ShortcutDataAccess.loadLedger()
                return !ledger.shortcutVisibleAccounts.isEmpty
            }
            guard hasVisibleAccounts else {
                throw ShortcutIntentError.noShortcutAccounts
            }
            let chosen = try await $account.requestValue("Which account?")
            targetAccountID = chosen.id
        }

        let output = try await MainActor.run {
            try ShortcutDataAccess.withSession { session, privacy in
                try Self.execute(accountID: targetAccountID, session: session, privacy: privacy)
            }
        }

        return .result(value: output.value, dialog: IntentDialog(stringLiteral: output.dialog))
    }
}

// MARK: - 4. Contribute to Savings Goal Intent

struct ContributeToSavingsGoalIntent: AppIntent {
    static var title: LocalizedStringResource { "Contribute to Savings Goal" }

    static var description: IntentDescription {
        IntentDescription(
            "Reserve funds from an active liquid account into a same-currency savings goal.",
            categoryName: "Savings Goals"
        )
    }

    static var openAppWhenRun: Bool { false }

    @Parameter(
        title: "Savings Goal",
        requestValueDialog: IntentDialog("Which savings goal?")
    )
    var goal: SavingsGoalShortcutEntity

    @Parameter(
        title: "Amount",
        requestValueDialog: IntentDialog("How much would you like to reserve?")
    )
    var amount: Double

    @Parameter(title: "Account")
    var account: AccountShortcutEntity?

    @Parameter(title: "Note")
    var note: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Reserve \(\.$amount) for \(\.$goal)") {
            \.$account
            \.$note
        }
    }

    init() {}

    init(goal: SavingsGoalShortcutEntity, amount: Double, account: AccountShortcutEntity? = nil, note: String? = nil) {
        self.goal = goal
        self.amount = amount
        self.account = account
        self.note = note
    }

    /// Only auto-fills `defaultShortcutAccountID` if that account is active, `displayAtShortcut == true`,
    /// `kind.isLiquid`, AND matches `goal.currencyCode`. Otherwise requests an account explicitly.
    static func resolveAccount(
        explicit explicitID: UUID?,
        for targetGoal: SavingsGoal,
        in ledger: Ledger
    ) -> ShortcutGoalAccountResolution {
        let visible = ledger.shortcutVisibleAccounts
        if let explicitID {
            guard let match = visible.first(where: { $0.id == explicitID }) else {
                return .notFound
            }
            guard match.kind.isLiquid && match.currencyCode == targetGoal.currencyCode else {
                return .ineligible(accountName: match.name, goalCurrency: targetGoal.currencyCode)
            }
            return .resolved(match)
        }

        if let defaultID = ledger.defaultShortcutAccountID,
           let defaultAccount = visible.first(where: { $0.id == defaultID }),
           defaultAccount.kind.isLiquid,
           defaultAccount.currencyCode == targetGoal.currencyCode {
            return .resolved(defaultAccount)
        }

        let eligible = visible.filter { $0.kind.isLiquid && $0.currencyCode == targetGoal.currencyCode }
        guard !eligible.isEmpty else {
            return .noEligibleAccounts(goalCurrency: targetGoal.currencyCode)
        }
        return .needsRequest
    }

    @MainActor
    static func execute(
        goalID: UUID,
        amount: Double,
        accountID: UUID,
        note: String?,
        date: Date = .now,
        session: AppModel,
        privacy: ShortcutPrivacySettings
    ) throws -> (event: GoalEvent, dialog: String) {
        guard let cents = ShortcutAmountParser.parseCents(amount) else {
            throw ShortcutIntentError.invalidAmount
        }
        guard let targetGoal = session.ledger.activeSavingsGoals.first(where: { $0.id == goalID }) else {
            throw ShortcutIntentError.goalNotFound
        }
        guard let sourceAccount = session.ledger.shortcutVisibleAccounts.first(where: { $0.id == accountID }) else {
            throw ShortcutIntentError.accountNotFound
        }
        guard sourceAccount.kind.isLiquid && sourceAccount.currencyCode == targetGoal.currencyCode else {
            throw ShortcutIntentError.accountNotEligibleForGoal(
                accountName: sourceAccount.name,
                goalCurrency: targetGoal.currencyCode
            )
        }

        let available = max(Int64(0), session.ledger.availableBalance(for: sourceAccount.id))
        guard cents <= available else {
            throw ShortcutIntentError.insufficientAvailableForGoal(
                accountName: sourceAccount.name,
                available: MoneyInput.display(available, currency: sourceAccount.currencyCode),
                hideBalances: privacy.masksAccountBalances
            )
        }

        let trimmedNote = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let event: GoalEvent
        do {
            event = try session.topUpSavingsGoal(
                goalID: targetGoal.id,
                accountID: sourceAccount.id,
                amount: cents,
                date: date,
                note: trimmedNote
            )
        } catch {
            throw ShortcutIntentError.mapStorageError(error)
        }

        let dialog: String
        if privacy.hideBalances {
            dialog = "Reserved funds from \(sourceAccount.name) into \(targetGoal.name)."
        } else {
            let formattedAmount = MoneyInput.display(cents, currency: targetGoal.currencyCode)
            dialog = "Reserved \(formattedAmount) from \(sourceAccount.name) into \(targetGoal.name)."
        }
        return (event, dialog)
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard ShortcutAmountParser.parseCents(amount) != nil else {
            throw ShortcutIntentError.invalidAmount
        }

        let resolution = try await MainActor.run { () -> ShortcutGoalAccountResolution in
            let ledger = try ShortcutDataAccess.loadLedger()
            guard let targetGoal = ledger.activeSavingsGoals.first(where: { $0.id == goal.id }) else {
                throw ShortcutIntentError.goalNotFound
            }
            return Self.resolveAccount(explicit: account?.id, for: targetGoal, in: ledger)
        }

        let sourceAccountID: UUID
        switch resolution {
        case .resolved(let resolved):
            sourceAccountID = resolved.id
        case .needsRequest:
            let chosen = try await $account.requestValue("Which account?")
            sourceAccountID = chosen.id
        case .ineligible(let accountName, let goalCurrency):
            throw ShortcutIntentError.accountNotEligibleForGoal(
                accountName: accountName,
                goalCurrency: goalCurrency
            )
        case .noEligibleAccounts(let goalCurrency):
            throw ShortcutIntentError.noEligibleAccountsForGoal(goalCurrency: goalCurrency)
        case .notFound:
            throw ShortcutIntentError.accountNotFound
        }

        let dialogText = try await MainActor.run {
            try ShortcutDataAccess.withSession { session, privacy in
                try Self.execute(
                    goalID: goal.id,
                    amount: amount,
                    accountID: sourceAccountID,
                    note: note,
                    session: session,
                    privacy: privacy
                ).dialog
            }
        }

        return .result(dialog: IntentDialog(stringLiteral: dialogText))
    }
}

// MARK: - App Shortcuts Provider (2 Ready-Made Shortcuts)

struct BroFinanceShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .teal }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogTransactionIntent(),
            phrases: [
                "Quick expense in \(.applicationName)",
                "Log expense in \(.applicationName)",
                "Log transaction in \(.applicationName)"
            ],
            shortTitle: "Quick Expense",
            systemImageName: "bolt.circle.fill"
        )
        AppShortcut(
            intent: OpenAddTransactionIntent(),
            phrases: [
                "Add transaction in \(.applicationName)",
                "New expense in \(.applicationName)"
            ],
            shortTitle: "Add Transaction",
            systemImageName: "plus.circle.fill"
        )
    }
}
