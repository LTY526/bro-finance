# Pay the bill and track your share

Record a $100 dinner once. The paying account shows the full charge. Food spending shows $25 immediately. Open **Owed to you** to record each repayment in the account that received it. The last repayment clears the balance. Income stays at $0.

## Build order

Land P1, P2, P3, P4, then P5. P1 and P2 can start independently on trunk. P3 needs both. P4 needs P3. P5 needs P4. The identifiers describe planned changes. No pull requests exist yet.

See the [codebase map](docs/architecture/overview.md) for the SwiftUI equivalents of the Angular and .NET folders. Paths below are relative to the repository root.

| Change | Planned files and folders | Review before merge |
| --- | --- | --- |
| P1. Ledger | Package.swift, src/Domain/, src/Application/, tests/DomainTests/, tests/ApplicationTests/ | Engineering |
| P2. iPhone app and SweetUI | App.xcodeproj/, src/App/, tests/AppTests/, tests/AppUITests/Launch/ | User |
| P3. Record a purchase | App.xcodeproj/, Package.swift, src/App/, src/Infrastructure/Data/, tests/InfrastructureTests/, tests/AppTests/, tests/AppUITests/Entry/ | User |
| P4. Split a purchase | src/App/Pages/Expenses/, src/App/Pages/Accounts/, tests/AppTests/, tests/AppUITests/Entry/ | User |
| P5. Collect repayments | src/App/Pages/, tests/AppTests/, tests/AppUITests/Collections/ | User |

Use poteto-mode throughout. The lead owns scope, interfaces and integration. Give each worker its row, the scenario below and the previous check results. Use gpt-6.2-sol at max effort for pstack workers. Run P1 and P2 separately. After each change, inspect the diff and repeat its scenario before starting dependent work. Attach unit output, live evidence and performance results. Stop for interaction review before merging P2 through P5.

## What belongs in the first build

Start with **Home**, **Accounts** and **Add**. Put **Split this bill** on a new or existing expense. Show **Owed to you** on Home when someone owes money. Opening a person's row shows the purchase and the amount left. Use local names. Nobody needs an invitation or another app.

Leave out tax relief, desktop pairing, achievements, streaks, trips, FAQ, feedback and referral features. Defer widgets. Budgets, automation, investments, imports and other Finnit modules remain undecided. The [Finnit audit](app-audit/finnit/audit-report.md) documents the reference app. It does not define the backlog.

Proposed defaults are local storage, one currency per ledger, equal shares and editable amounts. Start with native SwiftUI, Swift 6.2+ and iOS 26+ per [SweetUI](https://github.com/mangobyte-dev/sweetui). Copy only the components used. Keep their license and source revision. Use native sheets and account pickers. Keep money calculations outside views.

## Acceptance scenario

1. Enter $100 for Food on Card. Tap **Split this bill** and add A, B and C. Show **You + 3 friends**, **Your share $25** and **Owed to you $75** before Save. With four friends plus you, preview $20 each.
2. Save once. The Card history shows a $100 charge. Home shows $25 spent and $75 owed. Unpaid shares never increase the amount available to spend.
3. Record $25 from A into Bank. Record $10 from B into Wallet. Show B owing $15 and C owing $25. Close and reopen the app. The total still owed is $40.
4. Record B's $15 in Cash and C's $25 in Bank next month. Bank gained $50, Wallet gained $10 and Cash gained $15. Card still shows the original charge. Food stays at $25 in the purchase month. Neither month shows income from these payments.
5. Undo C's payment. Bank loses only that $25 credit and C owes $25 again. Correct the destination and save. The original charge stays intact.

The [throwaway comparison](scratch/split.py) prints cents. Run `python3 scratch/split.py`. Counting repayments as income produces $75 of false income. Subtracting them from spending leaves Food at $100 until someone pays. Assigning shares at purchase keeps Food at $25 throughout.

## Verification rules

Before each change, run the same probe on trunk and record the result. Use the same device, release build and fixture. For a missing operation, record that absence and use the absolute limit below for the first build. Repeat each probe 20 times after warmup. Fail if the median exceeds the listed limit or regresses over 20% against a comparable trunk result. These are proposed limits. No app timings exist yet.

### P1. Separate the payment from the expense

- [ ] Start on trunk. Use only P1 files.
- [ ] Define the purchase, split and repayment rules in Domain. Add commands, queries and a store protocol in Application. Exercise them with an in-memory store. Store amounts in integer minor units. A purchase has an ID, date, paying account, category, total, personal share and one identified share per friend. A repayment has its own ID, share ID, date, amount and receiving account.
- [ ] Derive spending from the personal share. Derive outstanding amounts from shares less repayments. Derive account activity from full charges and actual receipts. A card charge increases the card balance owed. Repayments never enter income.
- [ ] Unit check. Require shares to sum to the total. Allocate spare cents in displayed order. Check $20 across three people, unequal shares, partial payments, duplicate IDs, overpayment and undo.
- [ ] Live check. Run the built Swift package in a Swift session against steps 1 through 5. Inspect actual account activity and monthly totals after each event.
- [ ] Performance check. Time a month summary over 10,000 purchases with XCTest. Fail above 100 ms.

### P2. Establish the iPhone interface

- [ ] Start on trunk. Use only P2 files.
- [ ] Install the SweetUI theme and inspect metric-card for the spending total. Build the Home and Accounts navigation with an empty state and an Add sheet.
- [ ] Unit check. Verify the empty state and localized amount formatting.
- [ ] Live check. Launch on iPhone, open Add, cancel and switch tabs. Check light and dark modes and large text. No clipped amounts or inaccessible actions.
- [ ] Performance check. Measure launch with XCTApplicationLaunchMetric. Fail above 1.5 seconds.

### P3. Save one ordinary purchase

- [ ] Wait for P1 and P2. Use only P3 files.
- [ ] Add the Infrastructure package target. Connect the ledger to local persistence through AppDependencies.swift. Support bank, wallet, cash and credit card accounts. Save the whole purchase atomically. Default the personal share to the total.
- [ ] Unit check. Reopen a saved purchase. A failed save leaves no partial account change.
- [ ] Live check. Enter a $100 Food charge on Card, relaunch and find one $100 charge and $100 spent. Editing the title keeps one charge.
- [ ] Performance check. Measure Save through the refreshed Home total with signposts. Fail above 250 ms.

### P4. Split inside the expense

- [ ] Wait for P3. Use only P4 files.
- [ ] Open a sheet with **You** and **Equal** preselected. Add the participant list and live preview. Preserve the purchase ID when splitting an existing charge. Allow edits before repayment. Reject totals that do not balance.
- [ ] Unit check. Verify four and five participants, rounding, custom shares and cancel.
- [ ] Live check. Repeat steps 1 and 2 for a new expense and for the saved P3 expense separately. Each case ends with one charge and $25 spent.
- [ ] Performance check. Measure the last amount edit through preview refresh for ten people with signposts. Fail above 100 ms.

### P5. Record and correct repayments

- [ ] Wait for P4. Use only P5 files.
- [ ] Open **Record repayment** from Home or the expense. Prefill the unpaid balance. Let the user change the amount, receiving account and date. Show the destination before saving. Keep settled details on the expense.
- [ ] Guard against double saves. Require undoing linked payments before deleting or reallocating a paid share. Explain which payment blocks the edit.
- [ ] Unit check. Cover retry, partial payment, undo, month boundaries and a destination different from the paying account.
- [ ] Live check. Run all five steps on iPhone. Tap Save twice for A. Confirm a single credit. Verify that the last payment clears the Home reminder and leaves the settled purchase searchable in account history.
- [ ] Performance check. Measure repayment Save through the updated outstanding balance with signposts. Fail above 250 ms.
