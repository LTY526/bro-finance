# bro-finance

bro-finance is a local-first, iPhone-only ledger for iOS 26 and later. It uses Swift 6, SwiftUI and [SweetUI](src/App/Shared/SweetUI/SOURCE.md), vendored in `src/App/Shared/SweetUI/`.

## Run the app

1. Open `bro-finance.xcodeproj` in Xcode with Swift 6.2 or later and the iOS 26 SDK or later.
2. Choose the **bro-finance** scheme and an iPhone or iPhone simulator. For a physical device, select your development team under **Signing & Capabilities**.
3. Press **Run**. A new ledger starts with Bank, Wallet, Cash and Card at zero. The initial currency follows the device locale when supported and falls back to USD.

The project and [shared scheme](bro-finance.xcodeproj/xcshareddata/xcschemes/bro-finance.xcscheme) are checked in. For target changes, update [project.yml](project.yml) and run `xcodegen generate` with XcodeGen 2.44 or later.

## Use the three tabs

- **Home** shows the selected month’s spending, income and balance, plus unpaid shares across months. Tap **+** to record an **Expense**, **Income** or **Transfer**.
- **Accounts** shows balances and activity in each account’s currency. A transfer debits one account and credits another, even across currencies. Deleting an account hides it from new selections and keeps its transaction history.
- **Settings → Currency & Exchange Rates** lets you choose the base currency for summaries and set or reset manual exchange rates.

The bottom input tray starts at `0.00`. Type `1`, `2`, `3` to enter `1.23`. Tap a parent category to expand its subcategories in place. For foreign currency entries, enter the rate to calculate the converted amount or enter the converted amount to derive the rate.

## Split a dinner

Enter a $100 expense on Card, tap **Split this bill** and add three friends. An equal split assigns $25 to each person, including you. Choose **Custom** to set individual amounts.

Card takes the full $100 charge. Home initially shows $100 spent and $75 to collect. If a friend pays $10 into Wallet, Home shows $90 spent and $65 to collect. You can settle that friend’s remaining $15 or reopen it later. Neither action moves money. Once all three friends have paid $25 each, your out-of-pocket cost is $25.

## Storage and tests

The app saves `ledger.json` in its local Application Support directory. Removing the app can delete the ledger.

Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests or `./scripts/check.sh` for the full suite. The [runner](scripts/check.sh) requires an available iOS 26+ iPhone simulator and prefers a booted one. Set `SIMULATOR_ID` to choose one. Run UI tests sequentially on a single simulator. The script disables parallel testing.

See the [verification plan](project-plan.md) for worked examples and the [architecture guide](docs/architecture/overview.md) for the source and test map.
