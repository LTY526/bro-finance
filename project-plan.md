# bro-finance first revision

The first build covers the iPhone ledger, Home, Accounts, expense entry, splits and repayments. The local review branch is `revision/first`. UI review comes before merging these changes into `main`.

## Walk through a dinner

In Home, add a $100 Food expense on Card. Tap **Split this bill**, add A, B and C and leave **Equal** selected. Before saving, the preview shows **You + 3 friends**, **Your share $25** and **Owed to you $75**. With a fourth friend, each of the five people pays $20.

| Action | Personal spending | Still owed to you | Account change |
| --- | ---: | ---: | --- |
| Save dinner | $25 | $75 | Card owes $100 |
| A repays in full | $25 | $50 | Bank +$25 |
| B pays part | $25 | $40 | Wallet +$10 |
| Close and reopen | $25 | $40 | B owes $15 and C owes $25 |
| B pays the rest next month | $25 | $25 | Cash +$15 |
| C repays next month | $25 | $0 | Bank +$25 |
| Undo C's payment | $25 | $25 | Bank −$25 |
| Correct C's destination | $25 | $0 | Wallet +$25 |

The original card charge stays at $100. In the corrected ledger Bank has gained $25, Wallet $35 and Cash $15. All $25 of spending belongs to the dinner month. Repayments contribute $0 to income. Accounts reflects actual cash movements. An unpaid share does not increase an account balance.

[Preview the expense](docs/review/expense.png) · [Equal split](docs/review/split.png) · [Custom split](docs/review/custom.png) · [Saved dinner](docs/review/home.png) · [After reopening](docs/review/partial.png) · [Before the correction](docs/review/accounts.png) · [Dark mode](docs/review/home-dark.png)

## What to verify

| Work | Checks in the iPhone scheme |
| --- | --- |
| P1 · Ledger | [Purchase rules](tests/DomainTests/PurchaseTests.swift) divide integer cents in display order, starting with you. [Session tests](tests/ApplicationTests/LedgerSessionTests.swift) check stale drafts, IDs, calendar boundaries, failed saves and overpayments. |
| P2 · iPhone app and SweetUI | [Navigation](tests/AppUITests/FinanceUITests.swift) opens and cancels the first expense. [Money input tests](tests/AppTests/MoneyInputTests.swift) cover localized amounts. The app includes the [selected SweetUI sources and license](src/App/Shared/SweetUI/SOURCE.md). |
| P3 · Ordinary expenses | Enter a $100 purchase on Card, reopen it and find one charge. The [file tests](tests/InfrastructureTests/LocalPurchaseStoreTests.swift) exercise real temporary files and check that unreadable, newer or externally changed files survive. |
| P4 · Splitting | Split a new purchase or edit the existing one. Cancel a draft without changing the bill. The [draft tests](tests/AppTests/SplitDraftTests.swift) cover custom amounts, four or five people and $20 divided into $6.67, $6.67 and $6.66. |
| P5 · Repayments | The [iPhone flows](tests/AppUITests/FinanceUITests.swift) cover a double tap, partial payment, relaunch, cross-month spending, undo and corrections. [History tests](tests/AppTests/AccountActivityTests.swift) link both debits and receipts to the original purchase. |

Run `./scripts/check.sh` from the repository root. The [code map](docs/architecture/overview.md) follows a repayment from the SwiftUI sheet to the ledger file and back to Home.

## Scope

This revision has one local ledger and one currency. It uses local names for friends. It records payments manually and has no bank connection. Once any repayments exist, you can edit the title and category. Undo those payments before changing the amount, payer, date or allocation, or deleting the purchase.

Tax relief, desktop mode, achievements, trips, FAQ, feedback and referral flows are outside this revision. Widgets are deferred. The reference app audit stays outside the project.

## iPhone simulator timings

The first revision had no runnable predecessor. These are absolute checks against the original proposed limits. Each row gives the median of 20 measured samples after warm-up on an iPhone 18 Pro simulator with iOS 27.2 and Xcode 27.2. The measurement copy used the Release configuration with testability enabled. The app you run has no measurement hooks.

| Operation | Median | Proposed limit |
| --- | ---: | ---: |
| P1 · Summarize 10,000 split purchases in one month | 2.64 ms | 100 ms |
| P2 · Launch to first frame | 2,813 ms | 1,500 ms |
| P3 · Save an expense and update Home | 10.20 ms | 250 ms |
| P4 · Edit the total and update a ten-person split | 4.93 ms | 100 ms |
| P5 · Save a repayment and update the amount owed | 9.42 ms | 250 ms |

XCTest measured the monthly query with `XCTClockMetric` and first frame with `XCTApplicationLaunchMetric`. For P3 through P5, the measurement copy placed signposts at the save action or edit and the SwiftUI value change. It checked the resulting cents after each action. These intervals exclude keyboard input and the end of the sheet dismissal animation. The save checks used a small ledger.

**Launch missed its target.** For comparison, a SwiftUI screen with a single text label took 2,555 ms in the same launch test. Both runs used the same simulator. The app opened an existing ledger with four accounts and no purchases. The [20 timing samples](docs/review/timings.csv) show the variation within each run. A physical iPhone launch remains unmeasured.
