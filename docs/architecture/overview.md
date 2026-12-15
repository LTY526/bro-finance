# bro-finance architecture

The iPhone app targets iOS 26+ and uses Swift 6. [FinanceApp.swift](../../src/App/FinanceApp.swift) opens the ledger, registers Apple Shortcuts parameters and injects the observable session, privacy controls, appearance store and style preferences into SwiftUI. [AppDependencies.swift](../../src/App/AppDependencies.swift) defines `AppModel` as an alias for `LedgerSession`, provides `AppSessionRegistry` for live/background intent coordination, supplies initial accounts and chooses the storage URL. The app bundles [SweetUI](../../src/App/Shared/SweetUI/SOURCE.md) for theming, transaction rows and buttons.

The [local Swift package](../../Package.swift) separates the ledger rules in Domain, commands and queries in Application, and versioned JSON storage plus zero-dependency ZIP backups in Infrastructure. The app target owns SwiftUI views, receipt file storage, App Intents and iOS service integration.

## Code map for Angular and .NET developers

| Familiar role | Swift implementation |
| --- | --- |
| Angular shell and routes | [AppShell.swift](../../src/App/Layout/AppShell.swift) gives Home, Insights, Accounts and Settings separate navigation stacks and routes Shortcut deep-links. [SettingsView.swift](../../src/App/Pages/Settings/SettingsView.swift) also presents the ZIP/JSON backup pickers and confirmation dialogs. |
| Angular component and local form state | [ExpenseView.swift](../../src/App/Pages/Expenses/ExpenseView.swift) holds the transaction draft and coordinates the input tray, split editor, receipt attachments and Overspend Guard. |
| Shared state service | [LedgerSession.swift](../../src/Application/LedgerSession.swift) exposes the current ledger to views, supports `reload()` from disk and commits validated changes atomically. |
| .NET domain model | [Ledger.swift](../../src/Domain/Ledger.swift) enforces invariants across accounts, transactions, budgets, schedules, [SavingsGoal](../../src/Domain/Goals/SavingsGoal.swift), [InvestmentValuation](../../src/Domain/Investments/InvestmentValuation.swift) and [ReceiptAttachment](../../src/Domain/Receipts/ReceiptAttachment.swift). [Purchase.swift](../../src/Domain/Expenses/Purchase.swift) defines transactions, friend shares, repayments and `Uncategorized`. |
| Repository interface and implementation | [PurchaseStore.swift](../../src/Application/Interfaces/PurchaseStore.swift) defines load and save operations. [LocalPurchaseStore.swift](../../src/Infrastructure/Data/LocalPurchaseStore.swift) implements them with versioned JSON (schema v2, with clean v1 decoding). |

## Enter a transaction

`Purchase.Kind` covers Expense, Income and Transfer. The custom bottom [TransactionInputTray](../../src/App/Pages/Expenses/TransactionInputTray.swift) switches controls as the user moves between fields.

- [CalculatorEngine](../../src/App/Shared/Money/CalculatorEngine.swift) implements ATM/POS-style right-to-left cent entry (`0.00` → `0.01` → `0.12` → `1.23`), including zero-allowed evaluation for investment valuations.
- [CategoryCatalog](../../src/App/Shared/Categories/CategoryCatalog.swift) supplies groups by transaction kind and formats selections as `Parent/Subcategory`. **Settings → Categories** opens the [category manager](../../src/App/Pages/Settings/CategoryManagerView.swift). `"Uncategorized"` is reserved in [CategoryDefinition.swift](../../src/Domain/Categories/CategoryDefinition.swift) so user categories never collide with it.
- [FXConversion](../../src/App/Shared/Money/FXConversion.swift) supports conversion in both directions between rate and converted amount while retaining exact entered credits.
- [ReceiptsCardView](../../src/App/Pages/Expenses/Receipts/ReceiptsCardView.swift) and [ReceiptCaptureHelpers](../../src/App/Pages/Expenses/Receipts/ReceiptCaptureHelpers.swift) manage Camera, Photos, Files (`asCopy: true`) and VisionKit scanning. [ReceiptFileStore](../../src/App/Shared/Receipts/ReceiptFileStore.swift) downscales images (`<= 2048px`, JPEG 0.80), preserves raw PDFs under `Documents/Receipts/YYYY/MM/`, isolates test runs under temp storage and uses `ReceiptEditTracker` for cancel-safe additions and deferred deletions. [ReceiptPreviewSheet](../../src/App/Pages/Expenses/Receipts/ReceiptPreviewSheet.swift) provides dismissible previewing and [ReceiptsGalleryView](../../src/App/Pages/Expenses/Receipts/ReceiptsGalleryView.swift) exposes storage stats and `YYYY / MM` browsing.

[Account balances](../../src/Application/Features/Accounts/Queries/GetAccountBalance.swift) start from Domain’s `Ledger.cashFlowBalance(for:)` (opening balance plus purchase and repayment cash flows in `Int128`) and add cumulative resolved investment gains for `.investment` accounts.

## Home and Insights share a reporting period

**Settings → Month start day** stores a day from 1 through 28 in the ledger. The [monthly query](../../src/Application/Features/Expenses/Queries/GetMonthlySpending.swift) includes the start of that day and excludes the start of the next period. Both tabs use the same calculation, even when the period spans two calendar months.

[Home](../../src/App/Pages/Home/HomeView.swift) displays the selected period’s spending, income and balance alongside [GoalMovementRow](../../src/App/Shared/GoalMovementRow.swift) pot reserve/release entries. **List** adds unpaid shares from all months. [Calendar](../../src/App/Pages/Home/CalendarMonthView.swift) groups transactions by local day and reuses `transactionSummary` for daily totals.

[Search](../../src/App/Pages/Home/TransactionSearchView.swift) runs a [query across the ledger](../../src/Application/Features/Expenses/Queries/SearchTransactions.swift). It matches titles, categories (including a dedicated **Uncategorized** filter), transaction kinds, accounts, friends and tags. `Purchase.normalizeTags` strips leading hashes and deduplicates tags case-insensitively. Date and amount filters are inclusive.

[Insights](../../src/App/Pages/Insights/InsightsView.swift) combines budgets, charts and savings goals:

| View | Calculation |
| --- | --- |
| **Budgets** | [Monthly progress](../../src/Application/Features/Budgets/Queries/GetBudgetProgress.swift) compares net spending with an overall limit or a parent expense category limit. Status changes at 70%, 90% and 100%. |
| **Savings Goals** | [SavingsGoalsSection](../../src/App/Pages/Insights/SavingsGoals/SavingsGoalsSection.swift) renders a 2-column pot grid backed by [SaveSavingsGoal.swift](../../src/Application/Features/Goals/Commands/SaveSavingsGoal.swift). Virtual allocations reserve funds on active same-currency liquid accounts (`reserved <= max(0, balance)`) without changing account balances, net worth or budgets. [OverspendPotReleaseSheet](../../src/App/Pages/Insights/SavingsGoals/OverspendPotReleaseSheet.swift) and [CloseSavingsGoalSheet](../../src/App/Pages/Insights/SavingsGoals/CloseSavingsGoalSheet.swift) handle atomic reserve releases and goal closure. |
| **Spending breakdown** | [Category totals](../../src/Application/Features/Insights/Queries/GetCategoryBreakdown.swift) group positive net expenses by parent and subcategory (including `Uncategorized`). The [Swift Charts donut](../../src/App/Pages/Insights/SpendingBreakdownCard.swift) drills down to underlying transactions. |
| **Cash flow** | The [trend query](../../src/Application/Features/Insights/Queries/GetCashFlowTrend.swift) compares income and spending over 6 or 12 months in [CashFlowCard](../../src/App/Pages/Insights/CashFlowCard.swift). |

## Schedule a transaction

[RecurringSchedule](../../src/Domain/Schedules/RecurringSchedule.swift) stores a transaction template and its next due day. The original anchor day survives shorter months. **Rep/Inst.** turns a new draft into a schedule without posting a separate transaction.

[Due Queue](../../src/Application/Features/Schedules/Queries/GetDueQueue.swift) groups active schedules by local calendar day. Home shows overdue and due-today items in [Due now](../../src/App/Pages/Schedules/DueQueueBanner.swift). **Settings → Recurring & Installments** opens [SchedulesView](../../src/App/Pages/Schedules/SchedulesView.swift).

[Schedule commands](../../src/Application/Features/Schedules/Commands/SaveSchedule.swift) commit posted purchases and schedule advancement together. Auto-post evaluates due items individually on activation (after `LedgerSession.reload()`) and defers any occurrence that would breach a savings goal reserve invariant. [Local reminders](../../src/App/Shared/ScheduleReminderService.swift) omit amounts when balances are hidden and are disabled for test ledgers.

## Trace a split and repayment

1. **Split this bill** opens [SplitBillSheet](../../src/App/Pages/Expenses/SplitBillSheet.swift) within expense entry. [SplitDraft](../../src/App/Pages/Expenses/SplitDraft.swift) applies equal or custom shares to the expense. After repayment, the title, category, tags and split remain editable while locking kind, accounts, date, amounts and FX details.
2. [RepaymentSheet](../../src/App/Pages/Expenses/RepaymentSheet.swift) accepts full or partial repayments across currencies while preserving `Repayment.creditedAmount` and `Repayment.exchangeRate`.
3. [RecordRepayment.swift](../../src/Application/Features/Expenses/Commands/RecordRepayment.swift) routes record, settle and undo operations through the session. In [PurchaseDetailView](../../src/App/Pages/Expenses/PurchaseDetailView.swift), **Settle** and **Reopen** toggle `Share.isSettled` without moving money.
4. [HomeView](../../src/App/Pages/Home/HomeView.swift) combines [outstanding shares](../../src/Application/Features/Expenses/Queries/GetOutstandingShares.swift) with [monthly summary](../../src/Application/Features/Expenses/Queries/GetMonthlySpending.swift). `netCost` is `max(0, total - repaidTotal)` and `repaymentSurplus` credits income only when total repayments exceed the bill.

## Accounts, Investments, Balance History and Currencies

[AccountKind](../../src/Domain/Accounts/Account.swift) defines seven types. [AccountSummary](../../src/App/Pages/Accounts/AccountActivity.swift) converts visible balances to the reporting currency for [AccountsView](../../src/App/Pages/Accounts/AccountsView.swift).

- **Net worth** sums signed balances across all seven types, including Investment accounts and their cumulative valuation gains.
- **Available** sums liquid accounts (Bank, Wallet, Cash, Savings) minus active savings goal reserves.
- **Debt** sums amounts owed on Credit card and Loan accounts.

- **Investments** — [GetInvestmentReturns.swift](../../src/Application/Features/Investments/Queries/GetInvestmentReturns.swift) replays chronological `Int128` cash flows and [InvestmentValuation](../../src/Domain/Investments/InvestmentValuation.swift) snapshots (with a `23:59:59` backdated same-day tie-breaker) so deposits/withdrawals never inflate gain calculations. [InvestmentReturnsCard](../../src/App/Pages/Accounts/InvestmentReturnsCard.swift) renders Monthly/Yearly gain bars and [InvestmentValuationView](../../src/App/Pages/Accounts/InvestmentValuationView.swift) reuses the calculator tray for **New value** / **Return %** updates.
- **Balance History** — [GetBalanceHistory.swift](../../src/Application/Features/Accounts/Queries/GetBalanceHistory.swift) reconstructs multi-year W/M/Y series across `visibleAccounts`, honoring `Account.openedAt`, `monthStartDay`, closed-goal historical `releasedAllocations` and investment gains, with period category breakdowns decoupled from Insights `netCost`. [BalanceHistoryView](../../src/App/Pages/Accounts/BalanceHistoryView.swift) renders a 12-period sliding area chart with drag scrubbing, multi-year period pills and `PrivacyLock` chart masking.
- **Currencies** — **Settings → Currency & Exchange Rates** controls `Ledger.currencyCode` and manual FX overrides; `Ledger.convert` uses `Decimal` with `.plain` rounding.

## Apple Shortcuts

[BroFinanceIntents.swift](../../src/App/Shortcuts/BroFinanceIntents.swift) implements `LogTransactionIntent`, `OpenAddTransactionIntent`, `GetAccountBalanceIntent`, `ContributeToSavingsGoalIntent` and `BroFinanceShortcuts`. `AccountShortcutEntityQuery` omits `defaultResult()` so `Ask Each Time` (`defaultShortcutAccountID == nil`) always prompts interactively. Write intents validate finite positive amounts via `Decimal` cent-rounding, canonicalize categories case-insensitively (defaulting to `Uncategorized`), enforce Overspend Guard and handle `.completeFileProtection` errors cleanly. [ShortcutsCatalogView](../../src/App/Pages/Settings/ShortcutsCatalogView.swift) configures default and per-account visibility via [SaveShortcutSettings.swift](../../src/Application/Features/Shortcuts/Commands/SaveShortcutSettings.swift).

## Local storage and v2 ZIP backups

`LedgerSession.commit` applies mutations to a copy; `replaceLedger` validates and saves before publishing. [LocalPurchaseStore](../../src/Infrastructure/Data/LocalPurchaseStore.swift) writes schema v2 `ledger.json` atomically in Application Support (with complete file protection on physical iPhones) and decodes v1 files cleanly via `decodeIfPresent` defaults.

- [ZipArchive](../../src/Infrastructure/Data/ZipArchive.swift) provides a zero-dependency streaming ZIP reader/writer built on Apple’s `zlib` (`STORE` + `DEFLATE` + CRC-32) with strict security guards: Zip Slip path rejection, symlink/special-file rejection, duplicate-entry rejection, decompression bomb caps (`512 MB` total uncompressed, `5,000` entries) and safe skipping of `__MACOSX/` and `.DS_Store`.
- [LedgerBackup](../../src/Infrastructure/Data/LedgerBackup.swift) exports schema v2 `.zip` bundles (`bro-finance-backup-YYYY-MM-DD.zip`) containing `ledger.json` plus all existing referenced `Receipts/YYYY/MM/...` files, and auto-detects `.zip` or `.json` (schema v1 or v2) on restore. ZIP restore validates `ledger.json` inside a temporary staging directory before atomically swapping `Documents/Receipts/` and committing the ledger, rolling back both ledger and receipts on any error and deleting staged temp files on Cancel. CSV (`exportCSV`) remains export-only.

**Clear transactions** removes purchases, receipt files, splits, repayments, closed goals, active goal allocations/movements and investment valuations while keeping active goals, accounts, opening balances, budgets and schedules. **Reset all data** deletes all receipt files and restores the four default accounts after two confirmations.

## Appearance, privacy and developer preferences

- [AppearanceStore](../../src/App/Shared/AppearanceStore.swift) persists System/Light/Dark mode and 6 theme presets (`Evergreen`, `Ocean`, `Indigo`, `Ember`, `Rose`, `Graphite`), isolated from `UserDefaults.standard` when `BRO_FINANCE_TEST_LEDGER` is set. [Theme.swift](../../src/App/Shared/Theme.swift) resolves `Color.financeAccent`, `Color.financeHeroSurface` and `Color.financeHeroHighlight` dynamically across all views, coordinated with [AppearanceView](../../src/App/Pages/Settings/AppearanceView.swift) and `StyleDebugStore`.
- [PrivacyLock](../../src/App/Shared/PrivacyLock.swift) stores **Hide balances** and **Face ID / Passcode lock** in `UserDefaults`, outside the backup, and masks amounts across views, charts and Shortcuts dialogs.
- **Settings → Developer → Style Debug overlay** defaults to off in every build. [StyleDebugStore](../../src/App/Shared/StyleDebugStore.swift) and [StyleDebugOverlay](../../src/App/Shared/StyleDebugOverlay.swift) gate the floating control on the preference and the absence of `BRO_FINANCE_TEST_LEDGER`.

## Tests

With `BRO_FINANCE_TEST_LEDGER` set, the app uses a temporary ledger, temporary receipt storage, isolated Appearance and Privacy preferences, US locale initialization, disabled reminders and suppressed Style Debug overlay.

- **Domain:** [AccountTests](../../tests/DomainTests/AccountTests.swift), [BudgetTests](../../tests/DomainTests/BudgetTests.swift), [CategoryTests](../../tests/DomainTests/CategoryTests.swift), [InvestmentValuationTests](../../tests/DomainTests/InvestmentValuationTests.swift), [PurchaseTests](../../tests/DomainTests/PurchaseTests.swift), [SavingsGoalTests](../../tests/DomainTests/SavingsGoalTests.swift), [ScheduleTests](../../tests/DomainTests/ScheduleTests.swift), [ShortcutsDomainTests](../../tests/DomainTests/ShortcutsDomainTests.swift).
- **Application:** [BalanceHistoryTests](../../tests/ApplicationTests/BalanceHistoryTests.swift), [InvestmentReturnsTests](../../tests/ApplicationTests/InvestmentReturnsTests.swift), [LedgerSessionTests](../../tests/ApplicationTests/LedgerSessionTests.swift), [SavingsGoalSessionTests](../../tests/ApplicationTests/SavingsGoalSessionTests.swift), [ShortcutsSessionTests](../../tests/ApplicationTests/ShortcutsSessionTests.swift), [Wave2IntegrationTests](../../tests/ApplicationTests/Wave2IntegrationTests.swift).
- **Infrastructure:** [LocalPurchaseStoreTests](../../tests/InfrastructureTests/LocalPurchaseStoreTests.swift), [LedgerBackupTests](../../tests/InfrastructureTests/LedgerBackupTests.swift), [LedgerBackupV2Tests](../../tests/InfrastructureTests/LedgerBackupV2Tests.swift).
- **App:** [AccountActivityTests](../../tests/AppTests/AccountActivityTests.swift), [AppearanceStoreTests](../../tests/AppTests/AppearanceStoreTests.swift), [BroFinanceIntentsTests](../../tests/AppTests/BroFinanceIntentsTests.swift), [CalculatorEngineTests](../../tests/AppTests/CalculatorEngineTests.swift), [CategoryCatalogTests](../../tests/AppTests/CategoryCatalogTests.swift), [GoalMovementFeedTests](../../tests/AppTests/GoalMovementFeedTests.swift), [MoneyInputTests](../../tests/AppTests/MoneyInputTests.swift), [PrivacyLockTests](../../tests/AppTests/PrivacyLockTests.swift), [ReceiptFileStoreTests](../../tests/AppTests/ReceiptFileStoreTests.swift), [SplitDraftTests](../../tests/AppTests/SplitDraftTests.swift), [StyleDebugStoreTests](../../tests/AppTests/StyleDebugStoreTests.swift).

Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests, `./scripts/check.sh` for the full Debug suite or `./scripts/check.sh -configuration Release` for Release. The [test runner](../../scripts/check.sh) runs [UI flows](../../tests/AppUITests/FinanceUITests.swift) sequentially on one iPhone simulator.
