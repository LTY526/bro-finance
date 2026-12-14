# bro-finance architecture

The iPhone app targets iOS 26+ and uses Swift 6. [FinanceApp.swift](../../src/App/FinanceApp.swift) opens the ledger and injects the observable session into the SwiftUI environment. [AppDependencies.swift](../../src/App/AppDependencies.swift) defines `AppModel` as an alias for `LedgerSession`, supplies initial accounts and chooses the storage URL. The app vendors [SweetUI](../../src/App/Shared/SweetUI/SOURCE.md) in `src/App/Shared/SweetUI/`.

## Code map for Angular and .NET developers

| Familiar role | Swift implementation |
| --- | --- |
| Angular shell and routes | [AppShell.swift](../../src/App/Layout/AppShell.swift) gives Home, Accounts and Settings separate navigation stacks. [SettingsView.swift](../../src/App/Pages/Settings/SettingsView.swift) opens **Currency & Exchange Rates** inside Settings. |
| Angular component and local form state | [ExpenseView.swift](../../src/App/Pages/Expenses/ExpenseView.swift) holds the transaction draft and coordinates the input tray and split editor. |
| Shared state service | [LedgerSession.swift](../../src/Application/LedgerSession.swift) exposes the current ledger to views and commits changes. |
| .NET domain model | [Ledger.swift](../../src/Domain/Ledger.swift) enforces rules across accounts and transactions. [Purchase.swift](../../src/Domain/Expenses/Purchase.swift) defines the transaction, friend shares and repayments. |
| Repository interface and implementation | [PurchaseStore.swift](../../src/Application/Interfaces/PurchaseStore.swift) defines load and save operations. [LocalPurchaseStore.swift](../../src/Infrastructure/Data/LocalPurchaseStore.swift) implements them with versioned JSON. |

## Enter a transaction

`Purchase.Kind` covers Expense, Income and Transfer. The custom bottom [TransactionInputTray](../../src/App/Pages/Expenses/TransactionInputTray.swift) switches controls as the user moves between fields.

- [CalculatorEngine](../../src/App/Shared/Money/CalculatorEngine.swift) implements ATM/POS-style right-to-left cent entry. Starting at `0.00`, successive digits produce `0.01`, `0.12` and `1.23`.
- [CategoryCatalog](../../src/App/Shared/Categories/CategoryCatalog.swift) supplies groups by transaction kind and formats selections as `Parent/Subcategory`. The tray displays three parents per row and expands subcategories directly below the selected row.
- [FXConversion](../../src/App/Shared/Money/FXConversion.swift) supports conversion in both directions between rate and converted amount. It retains an exact entered credit for the same source amount, avoiding drift from a rounded rate.

[Account balances](../../src/Application/Features/Accounts/Queries/GetAccountBalance.swift) start with the opening balance. Expenses debit the full charge and income credits the account. A transfer debits `total` from the source and credits `destinationTotal` for a cross-currency transfer or the same amount for a same-currency transfer. Transfers do not affect monthly spending or income.

## Schedule a transaction

[RecurringSchedule](../../src/Domain/Schedules/RecurringSchedule.swift) stores a transaction template and its next due day. The original anchor day survives shorter months. **Rep/Inst.** turns a new draft into a schedule without posting a separate transaction. A schedule based on an existing transaction starts one interval later by default.

[Due Queue](../../src/Application/Features/Schedules/Queries/GetDueQueue.swift) groups active schedules by local calendar day. Home shows only overdue and due-today items. Settings opens the full manager. Monthly committed spend averages active expense amounts over a year in the ledger’s base currency.

[Schedule commands](../../src/Application/Features/Schedules/Commands/SaveSchedule.swift) commit the posted purchase and schedule advancement together. The original due day identifies the occurrence even when the user adjusts the amount, destination credit or transaction date. A skip advances the date without consuming an installment. Deleting a plan leaves posted purchases intact.

Auto-post is opt-in per schedule. The unlocked app processes due items on activation, day changes and when an automatic schedule becomes due. [Local reminders](../../src/App/Shared/ScheduleReminderService.swift) target the next occurrence at 9 AM local time on the selected day. They omit amounts when balances are hidden and are disabled for test ledgers.

## Trace a split and repayment

1. **Split this bill** opens [SplitBillSheet](../../src/App/Pages/Expenses/SplitBillSheet.swift) within expense entry. [SplitDraft](../../src/App/Pages/Expenses/SplitDraft.swift) applies equal or custom shares to the expense. After repayment, the title, category and split remain editable. Friends with payments must stay in the split. The ledger locks the transaction kind, accounts, date, amounts and FX details while repayments exist.
2. [RepaymentSheet](../../src/App/Pages/Expenses/RepaymentSheet.swift) accepts a full or partial repayment. For a different receiving currency, editing the rate updates the credit and editing the credit updates the rate. `Repayment.amount` reduces the debt in the paying account’s currency. `Repayment.creditedAmount` and `Repayment.exchangeRate` preserve the receiving amount and rate.
3. [RecordRepayment.swift](../../src/Application/Features/Expenses/Commands/RecordRepayment.swift) routes record, settle and undo operations through the session. **Settle remaining** can close a partial share in the same save. In [PurchaseDetailView](../../src/App/Pages/Expenses/PurchaseDetailView.swift), one tap on **Settle** or **Reopen** changes `Share.isSettled` without moving money. Undoing a payment reverses the actual credit.
4. [HomeView](../../src/App/Pages/Home/HomeView.swift) combines [outstanding shares](../../src/Application/Features/Expenses/Queries/GetOutstandingShares.swift) across months with a [monthly summary](../../src/Application/Features/Expenses/Queries/GetMonthlySpending.swift). The expense’s `netCost` is `max(0, total - repaidTotal)`. Only repayments above the entire bill contribute income through `repaymentSurplus`. Both figures follow the expense month, even for later repayments.

## Currencies and account history

[Account.currencyCode](../../src/Domain/Accounts/Account.swift) identifies the account currency. `Ledger.currencyCode` is the reporting base. `Ledger.exchangeRates` holds manual rates in base units per foreign unit. The ledger falls back to built-in rates and rebases overrides when the base changes. `Ledger.convert` multiplies integer cents by a decimal rate using `Decimal` and rounds to whole cents with `.plain` (half away from zero).

Deleting an account sets `Account.isDeleted`. The account remains in the ledger for historical lookups. `Ledger.activeAccounts` filters deleted accounts out of new selections and the list of active account currencies in Settings. At least one active account must remain.

## Save and test

`LedgerSession.commit` applies a change to a copy, validates it and saves it before publishing the new ledger. A failed write leaves the visible ledger unchanged. `LocalPurchaseStore` checks for changes since the last read and writes `ledger.json` atomically in Application Support. UI tests can select a temporary ledger through `BRO_FINANCE_TEST_LEDGER`.

Start with [calculator](../../tests/AppTests/CalculatorEngineTests.swift), [category](../../tests/AppTests/CategoryCatalogTests.swift) and [split draft](../../tests/AppTests/SplitDraftTests.swift) tests for input behavior. [Domain tests](../../tests/DomainTests/PurchaseTests.swift) cover money and share calculations. [Session tests](../../tests/ApplicationTests/LedgerSessionTests.swift) exercise transfers, repayments, currency changes and deletion. [Store tests](../../tests/InfrastructureTests/LocalPurchaseStoreTests.swift) cover persistence.

Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests. The full [test runner](../../scripts/check.sh) also runs [UI flows](../../tests/AppUITests/FinanceUITests.swift) sequentially on one iPhone simulator.
