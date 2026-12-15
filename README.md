# bro-finance

bro-finance is a local-first, iPhone-only ledger for iOS 26 and later. Track spending across currencies, split bills, plan recurring transactions and see how much of your monthly budget remains.

## Run the app

1. Open `bro-finance.xcodeproj` in Xcode with Swift 6.2 or later and the iOS 26 SDK or later.
2. Choose the **bro-finance** scheme and an iPhone or iPhone simulator. For a physical device, select your development team under **Signing & Capabilities**.
3. Press **Run**. A new ledger starts with Bank, Wallet, Cash and Card at zero. The initial currency follows the device locale when supported and falls back to USD.

The SwiftUI app bundles [SweetUI](src/App/Shared/SweetUI/SOURCE.md). The project and [shared scheme](bro-finance.xcodeproj/xcshareddata/xcschemes/bro-finance.xcscheme) are checked in. For target changes, update [project.yml](project.yml) and run `xcodegen generate` with XcodeGen 2.44 or later.

## Explore the four tabs

| Tab | What you can do |
| --- | --- |
| **Home** | Review unpaid shares across months in **List** or tap a day in **Calendar**. **Search** finds transactions by title, tag and other filters. Tap the eye to hide balances. |
| **Insights** | Set monthly **Budgets** overall or by expense category. Check your daily allowance. Swift Charts shows a spending breakdown by category and a 6- or 12-month cash flow comparison. |
| **Accounts** | Review **Net worth**, **Available** and **Debt** in your base currency. Search activity in each account’s currency. Reorder active accounts or archive one to keep its balance in totals and hide it from new transactions. |
| **Settings** | Manage categories, schedules, currencies, reporting periods, privacy, backups and developer controls. |

The seven account types are Bank, Wallet, Cash, Savings, Investment, Credit card and Loan. **Available** includes the first four. **Debt** totals amounts owed on credit cards and loans. Deleting an account removes it from these totals and keeps its transaction history.

## Record a transaction

On **Home**, tap **+** to record an **Expense**, **Income** or **Transfer**. The keypad starts at `0.00`. Type `1`, `2`, `3` to enter `1.23`. Tap a parent category to expand its subcategories and add tags such as `trip` to find the entry later. For a foreign currency, enter the rate to calculate the converted amount or enter the converted amount to derive the rate.

Use **Rep/Inst.** on a new entry to schedule it. Home’s Due Queue lists overdue items and today’s payments under **Due now**. With auto-post off, choose **Confirm → Post** to record a payment or **Skip** to advance the date without using an installment.

### Split a dinner

Enter a $100 expense on Card, tap **Split this bill** and add three friends. An equal split assigns $25 to each person, including you. Choose **Custom** to set individual amounts.

Card takes the full $100 charge. Home initially shows $100 spent and $75 to collect. If a friend pays $10 into Wallet, Home shows $90 spent and $65 to collect. You can settle that friend’s remaining $15 or reopen it later. Neither action moves money. Once all three friends have paid $25 each, your out-of-pocket cost is $25.

## Configure your ledger in Settings

- **Categories** lets you add, rename and reorder expense and income categories and subcategories.
- **Recurring & Installments** manages repeating transactions, installment counts, optional reminders and auto-posting when the app is open and unlocked.
- **Currency & Exchange Rates** sets the reporting currency and manual exchange rates. **Month start day** accepts 1–28. Choosing 25 groups November 25 through December 24 together on Home and in Insights.
- **Privacy** offers **Face ID / Passcode lock** and **Hide balances**. The eye buttons on Home and Insights control the same masking preference.
- **Developer → Style Debug overlay** is off by default, including in Release builds. Enable it to adjust colors, typography and spacing. Reset restores the style values and leaves the panel open.

## Back up your data

The app saves `ledger.json` in its local Application Support directory. Removing the app can delete the ledger. Under **Settings → Data & Backup**, export a JSON backup before changing devices. **Restore Backup** validates the file and asks before replacing the current ledger. CSV is a transaction export for spreadsheets. Only JSON backups can be restored.

Both exports include **unmasked amounts**, even when balances are hidden. Keep the files private. The app uses the iOS document picker (`UIDocumentPickerViewController` with `asCopy: true`) to import and export copies.

## Run tests

Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests or `./scripts/check.sh` for the full suite. The [runner](scripts/check.sh) requires an available iOS 26+ iPhone simulator and prefers iPhone 18 Pro. Set `SIMULATOR_ID` to choose one. The script disables parallel testing. Run UI tests sequentially on a single simulator.

See the [verification plan](project-plan.md) for worked examples and the [architecture guide](docs/architecture/overview.md) for the source and test map.
