# Find your way around the iPhone app

Start in `src/App/Pages` for what you see. Start in `src/Domain` for what the numbers mean. The directories below describe the planned app. The audit and the Python experiment stay outside its targets.

## Where to make a change

| Task | Start here, relative to src/ | Familiar equivalent |
| --- | --- | --- |
| Change the tabs or open a destination | App/Layout/AppShell.swift and App/AppRoutes.swift | Angular layout and app.routes.ts |
| Change the $100 expense form | App/Pages/Expenses/ExpenseView.swift | Angular page |
| Change the split preview or default participants | App/Pages/Expenses/SplitBillSheet.swift | Page-specific dialog component |
| Change the account selector used on several screens | App/Shared/AccountPicker/AccountPicker.swift | Angular shared/account-picker |
| Change a SweetUI style | App/Shared/SweetUI/ | Copied UI source, separate from app-specific controls |
| Wire storage into the app or swap in a preview store | App/AppDependencies.swift | Angular app.config.ts and .NET dependency registration |
| Record a payment against a friend's share | Application/Features/Expenses/Commands/RecordRepayment.swift | .NET command and handler |
| Load the outstanding list on Home | Application/Features/Expenses/Queries/GetOutstandingShares.swift | .NET query and result |
| Decide how to divide cents or reject an overpayment | Domain/Expenses/Purchase.swift | .NET domain entity |
| Change the storage contract | Application/Interfaces/PurchaseStore.swift | .NET interface, expressed as a Swift protocol |
| Change how a purchase is saved locally | Infrastructure/Data/LocalPurchaseStore.swift | .NET persistence implementation |

## Repository outline

```text
App.xcodeproj
Package.swift
src/
  App/
    FinanceApp.swift
    AppDependencies.swift
    AppRoutes.swift
    Layout/
    Pages/
      Home/
      Accounts/
      Expenses/
        ExpenseView.swift
        SplitBillSheet.swift
        RepaymentSheet.swift
    Shared/
      AccountPicker/
      SweetUI/
  Application/
    Features/
      Expenses/
        Commands/
        Queries/
    Interfaces/
  Domain/
    Accounts/
    Expenses/
    Money.swift
  Infrastructure/
    Data/
tests/
  DomainTests/
  ApplicationTests/
  InfrastructureTests/
  AppTests/
  AppUITests/
```

Use one Xcode app target and one local Swift package. Give the package three targets named Domain, Application and Infrastructure. Set each target's path explicitly in Package.swift to match the tree. Keep Pages, Layout and Shared as folders in the app target. Create folders when the first file needs them.

Domain knows nothing about SwiftUI or persistence. Application imports Domain and defines the operations and storage protocols. Infrastructure implements those protocols and can import both. The app wires them together in AppDependencies.swift. Page code calls the operations and never opens the database. P2 can use preview data until P3 connects the package.

## Trace a repayment

1. Open **Owed to you** on Home. GetOutstandingShares returns B's unpaid $25. Both Home and the original purchase can open RepaymentSheet.
2. Enter $10 and choose Wallet. The sheet owns the draft using SwiftUI's `@State`. A child control that edits the same value takes a `@Binding`. Cancel discards the draft.
3. Save calls RecordRepayment with a stable payment ID, share ID, amount, account and date. The command loads the purchase. Purchase checks the remaining amount and applies the payment. Keep the rule here so every entry point agrees.
4. LocalPurchaseStore saves the change atomically. Repeating the same payment ID must leave one Wallet credit. If saving fails, keep the draft open and show the error.
5. Refresh the outstanding list and account history after success. B owes $15, Wallet gained $10, Food remains $25 and income remains $0.

A SwiftUI View combines the component and its template. Use a separate observable model when several views share changing state. A simple sheet can keep its own draft. A command can be one Swift type with an execute method. A query can return a small read model. Introduce neither a command dispatcher nor a service wrapper just to forward a call.

## Reference paths

The Angular [accounts page](https://github.com/ModernZone/MZM.Assistant.UI/blob/efdedc0a7b1ce009e3e56a501445a5635522d599/src/app/pages/accounts/accounts.page.ts) keeps its [credit dialog](https://github.com/ModernZone/MZM.Assistant.UI/blob/efdedc0a7b1ce009e3e56a501445a5635522d599/src/app/pages/accounts/credit-dialog.component.ts) nearby. Both use the [quota service](https://github.com/ModernZone/MZM.Assistant.UI/blob/efdedc0a7b1ce009e3e56a501445a5635522d599/src/app/services/quota/quota.service.ts). Keep that page and dialog grouping. In this local app the typed application operation already provides the call boundary.

The .NET [quota controller](https://github.com/ModernZone/MZM.Assistant/blob/89232f665c99fd5f848b3e2288d3deaa6bcd64e8/src/Web/Controllers/QuotaController.cs) dispatches [CreditUserCommand](https://github.com/ModernZone/MZM.Assistant/blob/89232f665c99fd5f848b3e2288d3deaa6bcd64e8/src/Application/Features/Quota/Commands/CreditUserCommand.cs). The [ledger implementation](https://github.com/ModernZone/MZM.Assistant/blob/89232f665c99fd5f848b3e2288d3deaa6bcd64e8/src/Infrastructure/Services/QuotaLedger.cs) handles persistence. Keep the separation of responsibilities. Skip Web, HTTP clients and transport models while all operations run on the phone.
