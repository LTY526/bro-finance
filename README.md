# bro-finance

A local iPhone expense tracker built with SwiftUI and [SweetUI](src/App/Shared/SweetUI/SOURCE.md).

Pay a $100 dinner with Card and split it with A, B and C. Card shows the full $100 charge. Home shows $25 of personal spending immediately and $75 to collect. Each repayment credits the account you choose. It never adds income or changes your share of the purchase.

## Run on iPhone

1. Open [bro-finance.xcodeproj](bro-finance.xcodeproj) in Xcode with Swift 6.2 or later and the iOS 26 SDK or later.
2. Choose the **bro-finance** scheme and an iPhone with iOS 26 or later. For a physical phone, select your development team under **Signing & Capabilities**.
3. Press **Run**. On **Accounts**, confirm the currency before entering a purchase or a nonzero opening balance. The app starts with Bank, Wallet, Cash and Card at zero.

The project and shared scheme are checked in. If you add files or change targets, edit [project.yml](project.yml) and run `xcodegen generate` with XcodeGen 2.44 or later.

## Try a split

1. Tap **+** on Home. Enter the full amount, then choose the paying account and category. You can open an existing purchase and tap **Edit** to split it later.
2. Tap **Split this bill**. You are already included. Add three friends for a four-way split, or four friends for a five-way split. Choose **Custom** to set each friend's amount and keep the remainder as your share.
3. Check **Your share** and **Owed to you**. Tap **Done**, then **Save**.
4. Tap a friend on Home to record a full or partial repayment. Choose the receiving account each time. A $10 repayment on a $25 share leaves $15 outstanding.
5. To correct a payment, open the expense and tap **Undo repayment**. Confirm the reversal and record the correct amount or account. The original charge stays in place.

Home shows spending for the selected month and unpaid shares across all months. Accounts shows the actual debits and credits. Open an account to search its history by title, category or friend.

## Data and tests

The app stores one ledger in its local Application Support directory. The currency defaults to a supported device currency, including MYR, with USD as the fallback. There is no sync, export or in-app backup in this revision. Removing the app can delete the ledger.

Press **Command-U** in Xcode or run `./scripts/check.sh` with an iPhone simulator installed. The script selects a booted iPhone when possible. Pass `SIMULATOR_ID` to choose one. Tests use separate temporary ledgers.

See the [Angular and .NET code map](docs/architecture/overview.md) to trace a repayment through the Swift source, or the [first revision checks](project-plan.md) to review the expected balances.
