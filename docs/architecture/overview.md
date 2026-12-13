# Find your way around the iPhone app

A SwiftUI `View` combines an Angular component and its template. Look in `body` for both the controls and their event handlers.

## Start in the layer you know

- [App](../../src/App/) follows the Angular split between [Layout](../../src/App/Layout/), [Pages](../../src/App/Pages/) and [Shared](../../src/App/Shared/). The expense form, split sheet, details and repayment sheet live together in [Expenses](../../src/App/Pages/Expenses/).
- [Application](../../src/Application/) groups commands and queries by feature. A command changes the ledger through [LedgerSession](../../src/Application/LedgerSession.swift). A query reads a value, such as the [monthly spending summary](../../src/Application/Features/Expenses/Queries/GetMonthlySpending.swift).
- [Domain](../../src/Domain/) holds the account, purchase and ledger rules. A purchase owns its shares and repayments. It stores amounts in cents and derives your share by subtracting your friends' shares from the total.
- [Infrastructure](../../src/Infrastructure/) implements the application's storage protocol. There is one writer and one versioned JSON file. The store checks for changes on disk before it replaces the file.

## Find a control

| What you want to change | Where to start | Angular or .NET equivalent |
| --- | --- | --- |
| Home and Accounts tabs | [AppShell](../../src/App/Layout/AppShell.swift) gives each tab its own `NavigationStack`. | Angular layout and router outlets |
| Expense entry and split preview | [ExpenseView](../../src/App/Pages/Expenses/ExpenseView.swift) and [SplitBillSheet](../../src/App/Pages/Expenses/SplitBillSheet.swift) | Page and dialog components |
| Account selection across forms | [AccountPicker](../../src/App/Shared/AccountPicker/AccountPicker.swift) | Shared form control |
| Which store the app opens | [AppDependencies](../../src/App/AppDependencies.swift) creates the session and selects the ledger file. | .NET dependency registration |

[FinanceApp](../../src/App/FinanceApp.swift) calls `AppModel.open()` and passes the result to the view hierarchy with `.environment(model)`. A child view reads the same instance with `@Environment(AppModel.self)`. Go to `LedgerSession` for its implementation. `AppModel` is a type alias.

## Trace a repayment

1. On [Home](../../src/App/Pages/Home/HomeView.swift), tap a friend under **Owed to you**. The button sets `collecting`. SwiftUI presents [RepaymentSheet](../../src/App/Pages/Expenses/RepaymentSheet.swift) with the purchase and share IDs.
2. Enter $10 against a $25 share and choose **Wallet**. `RepaymentForm` keeps the draft in `@State`. The picker edits that state through the `$accountID` binding.
3. Tap **Save**. The form builds a `Repayment` and calls `model.record`. [RecordRepayment.swift](../../src/Application/Features/Expenses/Commands/RecordRepayment.swift) defines this command as a method in an extension of `LedgerSession`.
4. [LedgerSession.commit](../../src/Application/LedgerSession.swift) copies the ledger and applies the command to the copy. [Ledger.validate](../../src/Domain/Ledger.swift) calls [Purchase.validate](../../src/Domain/Expenses/Purchase.swift), which checks the receiving account and rejects payments above the unpaid amount.
5. The session passes the changed ledger to [PurchaseStore.save](../../src/Application/Interfaces/PurchaseStore.swift). [LocalPurchaseStore](../../src/Infrastructure/Data/LocalPurchaseStore.swift) writes the JSON file atomically. If the save fails, the session keeps the old ledger and the form shows an error with the draft still open.
6. After the save succeeds, `commit` assigns `ledger = next` and the form dismisses. SwiftUI tracks Home's reads of the `@Observable` session. Home reads [outstandingShares](../../src/Application/Features/Expenses/Queries/GetOutstandingShares.swift) again and shows $15 for that friend.

## Where to find tests

[Package.swift](../../Package.swift) defines Domain, Application, Infrastructure, and their test targets. See [failedSaveAndRetry](../../tests/ApplicationTests/LedgerSessionTests.swift) for what happens when the store throws.

[project.yml](../../project.yml) includes those same test sources in the iPhone scheme alongside [app unit tests](../../tests/AppTests/) and UI tests. [testDinnerRepaymentsAndUndo](../../tests/AppUITests/FinanceUITests.swift) checks the $15 balance after relaunch.

## Reference paths

The Angular [accounts page](https://github.com/ModernZone/MZM.Assistant.UI/blob/efdedc0a7b1ce009e3e56a501445a5635522d599/src/app/pages/accounts/accounts.page.ts) keeps its [credit dialog](https://github.com/ModernZone/MZM.Assistant.UI/blob/efdedc0a7b1ce009e3e56a501445a5635522d599/src/app/pages/accounts/credit-dialog.component.ts) nearby. Both use the [quota service](https://github.com/ModernZone/MZM.Assistant.UI/blob/efdedc0a7b1ce009e3e56a501445a5635522d599/src/app/services/quota/quota.service.ts). In SwiftUI, the expense page and its sheets share a folder. The repayment form calls the shared session directly.

The .NET [quota controller](https://github.com/ModernZone/MZM.Assistant/blob/89232f665c99fd5f848b3e2288d3deaa6bcd64e8/src/Web/Controllers/QuotaController.cs) dispatches [CreditUserCommand](https://github.com/ModernZone/MZM.Assistant/blob/89232f665c99fd5f848b3e2288d3deaa6bcd64e8/src/Application/Features/Quota/Commands/CreditUserCommand.cs). The [ledger implementation](https://github.com/ModernZone/MZM.Assistant/blob/89232f665c99fd5f848b3e2288d3deaa6bcd64e8/src/Infrastructure/Services/QuotaLedger.cs) handles persistence. Here the command runs on the phone and calls the store through a Swift protocol, the equivalent of a .NET interface.
