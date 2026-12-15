# bro-finance architecture

The iPhone app targets iOS 26+ and uses Swift 6. [FinanceApp.swift](../../src/App/FinanceApp.swift) opens the ledger and injects the observable session, privacy controls and style preferences into SwiftUI. [AppDependencies.swift](../../src/App/AppDependencies.swift) defines `AppModel` as an alias for `LedgerSession`, supplies initial accounts and chooses the storage URL. The app bundles [SweetUI](../../src/App/Shared/SweetUI/SOURCE.md) for theming, transaction rows and buttons.

The [local Swift package](../../Package.swift) separates the ledger rules in Domain, commands and queries in Application, and JSON storage and backups in Infrastructure. The app target owns the views and the integration with iOS services.

## Code map for Angular and .NET developers

| Familiar role | Swift implementation |
| --- | --- |
| Angular shell and routes | [AppShell.swift](../../src/App/Layout/AppShell.swift) gives Home, Insights, Accounts and Settings separate navigation stacks. [SettingsView.swift](../../src/App/Pages/Settings/SettingsView.swift) also presents the backup pickers and confirmation dialogs. |
| Angular component and local form state | [ExpenseView.swift](../../src/App/Pages/Expenses/ExpenseView.swift) holds the transaction draft and coordinates the input tray and split editor. |
| Shared state service | [LedgerSession.swift](../../src/Application/LedgerSession.swift) exposes the current ledger to views and commits changes. |
| .NET domain model | [Ledger.swift](../../src/Domain/Ledger.swift) enforces rules across accounts and transactions. [Purchase.swift](../../src/Domain/Expenses/Purchase.swift) defines the transaction, friend shares and repayments. |
| Repository interface and implementation | [PurchaseStore.swift](../../src/Application/Interfaces/PurchaseStore.swift) defines load and save operations. [LocalPurchaseStore.swift](../../src/Infrastructure/Data/LocalPurchaseStore.swift) implements them with versioned JSON. |

## Enter a transaction

`Purchase.Kind` covers Expense, Income and Transfer. The custom bottom [TransactionInputTray](../../src/App/Pages/Expenses/TransactionInputTray.swift) switches controls as the user moves between fields.

- [CalculatorEngine](../../src/App/Shared/Money/CalculatorEngine.swift) implements ATM/POS-style right-to-left cent entry. Starting at `0.00`, successive digits produce `0.01`, `0.12` and `1.23`.
- [CategoryCatalog](../../src/App/Shared/Categories/CategoryCatalog.swift) supplies groups by transaction kind and formats selections as `Parent/Subcategory`. **Settings → Categories** opens the [category manager](../../src/App/Pages/Settings/CategoryManagerView.swift). Reordering changes the tray order. Renaming a group updates matching transactions, schedules and category budgets.
- [FXConversion](../../src/App/Shared/Money/FXConversion.swift) supports conversion in both directions between rate and converted amount. It retains an exact entered credit for the same source amount, avoiding drift from a rounded rate.

[Account balances](../../src/Application/Features/Accounts/Queries/GetAccountBalance.swift) start with the opening balance. Expenses debit the full charge and income credits the account. A transfer debits `total` from the source and credits `destinationTotal` for a cross-currency transfer or the same amount for a same-currency transfer. Transfers do not affect monthly spending or income.

## Home and Insights share a reporting period

**Settings → Month start day** stores a day from 1 through 28 in the ledger. The [monthly query](../../src/Application/Features/Expenses/Queries/GetMonthlySpending.swift) includes the start of that day and excludes the start of the next period. Both tabs use the same calculation, even when the period spans two calendar months.

[Home](../../src/App/Pages/Home/HomeView.swift) displays the selected period’s spending, income and balance. **List** adds unpaid shares from all months. [Calendar](../../src/App/Pages/Home/CalendarMonthView.swift) groups transactions by local day and reuses `transactionSummary` for daily totals. Selecting a day filters the rows and sets the initial date for a new entry.

[Search](../../src/App/Pages/Home/TransactionSearchView.swift) runs a [query across the ledger](../../src/Application/Features/Expenses/Queries/SearchTransactions.swift). It matches titles, categories, transaction kinds, accounts, friends and tags. `Purchase.normalizeTags` strips leading hashes and deduplicates tags case-insensitively. Date and amount filters are inclusive. The amount filter uses the original transaction total converted to the base currency. The result summary uses net spending after repayments.

[Insights](../../src/App/Pages/Insights/InsightsView.swift) uses the same monthly totals for budgets and charts.

| View | Calculation |
| --- | --- |
| **Budgets** | [Monthly progress](../../src/Application/Features/Budgets/Queries/GetBudgetProgress.swift) compares net spending with an overall limit or a parent expense category limit. The daily allowance divides a positive remainder by the days left, including today. Status changes at 70%, 90% and 100%. |
| **Spending breakdown** | [Category totals](../../src/Application/Features/Insights/Queries/GetCategoryBreakdown.swift) group positive net expenses by parent and subcategory. The [Swift Charts donut](../../src/App/Pages/Insights/SpendingBreakdownCard.swift) shows each parent’s share. Expanding a row leads to the underlying transactions. |
| **Cash flow** | The [trend query](../../src/Application/Features/Insights/Queries/GetCashFlowTrend.swift) includes the selected period and works back over 6 or 12 months. [Grouped bars](../../src/App/Pages/Insights/CashFlowCard.swift) compare income and spending, with the total net shown below. |

## Schedule a transaction

[RecurringSchedule](../../src/Domain/Schedules/RecurringSchedule.swift) stores a transaction template and its next due day. The original anchor day survives shorter months. **Rep/Inst.** turns a new draft into a schedule without posting a separate transaction. A schedule based on an existing transaction starts one interval later by default. Splits and tags belong to individual transactions.

[Due Queue](../../src/Application/Features/Schedules/Queries/GetDueQueue.swift) groups active schedules by local calendar day. Home shows only overdue and due-today items in [Due now](../../src/App/Pages/Schedules/DueQueueBanner.swift), independent of the selected month. **Settings → Recurring & Installments** opens the [full manager](../../src/App/Pages/Schedules/SchedulesView.swift). Monthly committed spend averages active expense amounts over a year in the ledger’s base currency.

[Schedule commands](../../src/Application/Features/Schedules/Commands/SaveSchedule.swift) commit the posted purchase and schedule advancement together. The original due day identifies the occurrence even when the user adjusts the amount, destination credit or transaction date. A skip advances the date without consuming an installment. Deleting a plan leaves posted purchases intact.

Auto-post is opt-in per schedule. The unlocked app processes due items on activation, day changes and when an automatic schedule becomes due. [Local reminders](../../src/App/Shared/ScheduleReminderService.swift) target the next occurrence at 9 AM local time on the selected day. They omit amounts when balances are hidden and are disabled for test ledgers.

## Trace a split and repayment

1. **Split this bill** opens [SplitBillSheet](../../src/App/Pages/Expenses/SplitBillSheet.swift) within expense entry. [SplitDraft](../../src/App/Pages/Expenses/SplitDraft.swift) applies equal or custom shares to the expense. After repayment, the title, category, tags and split remain editable. Friends with payments must stay in the split. The ledger locks the transaction kind, accounts, date, amounts and FX details while repayments exist.
2. [RepaymentSheet](../../src/App/Pages/Expenses/RepaymentSheet.swift) accepts a full or partial repayment. For a different receiving currency, editing the rate updates the credit and editing the credit updates the rate. `Repayment.amount` reduces the debt in the paying account’s currency. `Repayment.creditedAmount` and `Repayment.exchangeRate` preserve the receiving amount and rate.
3. [RecordRepayment.swift](../../src/Application/Features/Expenses/Commands/RecordRepayment.swift) routes record, settle and undo operations through the session. **Settle remaining** can close a partial share in the same save. In [PurchaseDetailView](../../src/App/Pages/Expenses/PurchaseDetailView.swift), one tap on **Settle** or **Reopen** changes `Share.isSettled` without moving money. Undoing a payment reverses the actual credit.
4. [HomeView](../../src/App/Pages/Home/HomeView.swift) combines [outstanding shares](../../src/Application/Features/Expenses/Queries/GetOutstandingShares.swift) across months with a [monthly summary](../../src/Application/Features/Expenses/Queries/GetMonthlySpending.swift). The expense’s `netCost` is `max(0, total - repaidTotal)`. Only repayments above the entire bill contribute income through `repaymentSurplus`. Both figures follow the expense month, even for later repayments.

## Accounts and currencies

[AccountKind](../../src/Domain/Accounts/Account.swift) defines seven types. [AccountSummary](../../src/App/Pages/Accounts/AccountActivity.swift) converts visible balances to the reporting currency for [Accounts](../../src/App/Pages/Accounts/AccountsView.swift).

- **Net worth** sums signed balances across all seven types, including Investment.
- **Available** sums Bank, Wallet, Cash and Savings balances.
- **Debt** sums amounts owed on Credit card and Loan accounts. A positive credit on either increases net worth without reducing other debts.

`Ledger.activeAccounts` supplies new transaction choices and the order edited in Accounts. Archived accounts stay in `visibleAccounts`, retain searchable activity and contribute to all applicable totals. Deleting an account sets `isDeleted` and removes it from visible totals while preserving historical references. Archiving or deleting an account pauses its schedules. At least one account must remain active.

**Settings → Currency & Exchange Rates** controls the reporting base (`Ledger.currencyCode`) and manual rates in base units per foreign unit. Each account retains its own currency. The ledger uses built-in rates as a fallback. Changing the base rebases overrides and converts budget limits. `Ledger.convert` multiplies integer cents by a decimal rate using `Decimal` and rounds to whole cents with `.plain` (half away from zero).

## Local storage and backups

`LedgerSession.commit` applies a change to a copy. `replaceLedger` validates it and saves it before publishing the new ledger. A failed write leaves the visible ledger unchanged. `LocalPurchaseStore` checks for changes since the last read and writes `ledger.json` atomically in Application Support, with complete file protection on physical iPhones.

[LedgerBackup](../../src/Infrastructure/Data/LedgerBackup.swift) exports a versioned JSON envelope containing the full ledger and export metadata. CSV contains one row per transaction. Both exports include unmasked amounts. **Settings → Data & Backup** presents `UIDocumentPickerViewController` with `asCopy: true` for both directions. Export stages a temporary file and cleans it up on dismissal. Import reads a copy with `NSFileCoordinator`, checks the JSON schema and validates the ledger before asking the user to replace current data. CSV is export-only.

**Clear transactions** removes purchases, splits and repayments while keeping accounts, opening balances, budgets and schedules. **Reset all data** replaces the ledger with the four initial accounts in the current base currency after two confirmations.

## Privacy and developer preferences

[PrivacyLock](../../src/App/Shared/PrivacyLock.swift) stores **Hide balances** and **Face ID / Passcode lock** in `UserDefaults`, outside the backup. The eye controls on Home and Insights share the masking setting with Settings. Hidden amounts use a spoken accessibility label. With app lock enabled, launch and backgrounding put the app in the locked state. Unlock uses LocalAuthentication’s device owner policy.

**Settings → Developer → Style Debug overlay** defaults to off in every build. [StyleDebugStore](../../src/App/Shared/StyleDebugStore.swift) persists `styleDebug.showOverlay` separately from the style keys. Reset restores typography, layout and accent values without closing the panel. Disabling the overlay closes the panel and retains the style values. The [overlay modifier](../../src/App/Shared/StyleDebugOverlay.swift) gates both the floating button and the panel on the preference and the absence of `BRO_FINANCE_TEST_LEDGER`.

## Tests

With `BRO_FINANCE_TEST_LEDGER` set, the app uses a temporary ledger and a US locale for initialization, skips reminders, isolates privacy preferences and suppresses the overlay. [Style Debug tests](../../tests/AppTests/StyleDebugStoreTests.swift) use isolated defaults suites.

Start with [calculator](../../tests/AppTests/CalculatorEngineTests.swift), [category](../../tests/AppTests/CategoryCatalogTests.swift) and [split draft](../../tests/AppTests/SplitDraftTests.swift) tests for input behavior. [Domain tests](../../tests/DomainTests/PurchaseTests.swift) cover money and share calculations. [Session tests](../../tests/ApplicationTests/LedgerSessionTests.swift) cover commands and queries across features. [Store tests](../../tests/InfrastructureTests/LocalPurchaseStoreTests.swift) cover local persistence. [Backup tests](../../tests/InfrastructureTests/LedgerBackupTests.swift) cover JSON restore and CSV export.

Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests. The full [test runner](../../scripts/check.sh) also runs [UI flows](../../tests/AppUITests/FinanceUITests.swift) sequentially on one iPhone simulator.
