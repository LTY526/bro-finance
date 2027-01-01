# Search, calendar & privacy

Search, calendar, and privacy let a user find transactions by text, tag, kind, or Uncategorized status, inspect transactions by day in Calendar view, mask monetary amounts across tabs with Hide balances, and clear transactions safely with automatic pre-clear backup recovery.

## Sub-features

- `search-query-filter` searches by tag or title and filters by transaction kind (`Expense`, `Income`, `Transfer`) and `Uncategorized`.
- `home-calendar` toggles Home to **Calendar** view, jumps to **Today**, and opens a day's transaction detail.
- `privacy-mask` toggles Hide balances from Home (or Settings), replacing amounts with `••••` (`Hidden amount` accessibility label) across Home and Audit Log.
- `clear-and-recover` clears all transactions via Settings (writing a mandatory `Before clear` safety snapshot) and restores them from **Auto Backups**.

## How to get to it (user POV)

- Tap the magnifying glass (`home.search`) in the top-right toolbar on **Home**.
- Switch the **List / Calendar** segmented control (`home.viewMode`) on **Home**.
- Tap the eye button (`home.privacyToggle` on **Home** or `insights.privacyToggle` on **Insights**) or toggle **Hide balances** (`settings.hideBalances`) in **Settings**.
- Open **Settings**, scroll to **Data & Backup**, and use **Auto Backups** (`settings.autoBackups`), **Audit Log** (`settings.auditLog`), or **Clear transactions** (`settings.clearTransactions`).

## Driving it with control-bro-finance

Preconditions:

- `"$CONTROL" doctor` reports `"healthy": true` on a clean baseline ledger.

- **Seed a tagged expense.** Record a `$100.00` `Dinner` expense on `Card` tagged `trip`. Run `"$CONTROL" tap --id home.add`, `"$CONTROL" tap --id tray.field.account`, `"$CONTROL" tap --id tray.account.Card`, `"$CONTROL" tap --id tray.field.amount`, `"$CONTROL" digits 10000`, `"$CONTROL" type --id tray.field.note --value "Dinner"`, `"$CONTROL" tap --id keyboard.done`, `"$CONTROL" tap --id expense.tags.toggle`, `"$CONTROL" type --id expense.tags.input --value "trip"`, `"$CONTROL" tap --id expense.save`, and `"$CONTROL" wait --id home.expense.0`.
- **Search by tag and filter by kind.** Open Search, type `trip`, test empty Income filter, then Expense filter. Run `"$CONTROL" tap --id home.search`, `"$CONTROL" type --id search.input --value "trip"`, `"$CONTROL" tap --id search.kind.income`, `"$CONTROL" wait --id search.result.0 --gone`, `"$CONTROL" tap --id search.kind.expense`, `"$CONTROL" wait --id search.result.0 --label-contains "Dinner"`. Capture `"$CONTROL" screenshot --out search-and-privacy/01-search-results.png`. Tap the result (`"$CONTROL" tap --id search.result.0`) and verify `"$CONTROL" wait --id detail.tags`.
- **Check Calendar view.** Navigate back to Home and switch to Calendar. Run `"$CONTROL" tab Home`, `"$CONTROL" tap --predicate 'type == "XCUIElementTypeButton" AND label == "Calendar"'`, `"$CONTROL" tap --id calendar.today`, and `"$CONTROL" wait --id home.expense.0 --label-contains "Dinner"`. Capture `"$CONTROL" screenshot --out search-and-privacy/02-calendar.png`.
- **Toggle Hide balances.** Tap the eye button and verify masking. Run `"$CONTROL" tap --id home.privacyToggle`, `"$CONTROL" wait --id home.spent --label-equals "Hidden amount"`, capture `"$CONTROL" screenshot --out search-and-privacy/03-masked.png`, then restore visibility with `"$CONTROL" tap --id home.privacyToggle` and `"$CONTROL" wait --id home.spent --label-equals '$100.00'`.
- **Clear transactions and restore from safety snapshot.** Switch to **Settings**, clear transactions, confirm Home is empty, then restore the `Before clear` snapshot from **Auto Backups**. Run `"$CONTROL" tab Settings`, `"$CONTROL" tap --id settings.clearTransactions --scroll up`, `"$CONTROL" tap --type XCUIElementTypeButton --id settings.clearTransactionsConfirm`, `"$CONTROL" tab Home`, `"$CONTROL" wait --id home.spent --label-equals '$0.00'`. Restore via `"$CONTROL" tab Settings`, `"$CONTROL" tap --id settings.autoBackups --scroll up`, `"$CONTROL" wait --id autoBackups.snapshot.0 --label-contains "Before clear"`, `"$CONTROL" tap --id autoBackups.snapshot.0`, `"$CONTROL" tap --type XCUIElementTypeButton --id autoBackups.restoreConfirm`, `"$CONTROL" tap --type XCUIElementTypeButton --label "OK"`, `"$CONTROL" tab Home`, and `"$CONTROL" wait --id home.spent --label-equals '$100.00'`.
- **Proof.** Capture restored Home screenshot, accessibility tree, and disk state (including `Backup restored` in `recent_audit`). Run `"$CONTROL" screenshot --out search-and-privacy/04-restored-home.png`, `"$CONTROL" tree --out search-and-privacy/04-restored-home.tree.txt`, and `"$CONTROL" inspect-ledger --out search-and-privacy/04-ledger.json`.

## Gotchas

- Under Hide balances, the visual mask is `••••`, while VoiceOver/accessibility labels report `Hidden amount`; assert `--label-equals "Hidden amount"` in UI checks.
- **Face ID / Passcode lock** (`settings.biometricLock`) cannot be enabled on an iOS Simulator without an enrolled device passcode; attempting to toggle it displays an alert instead of locking.
- Clearing transactions removes all purchases, receipts, goals, and valuations while preserving accounts (`Cash`, `Bank`, `Wallet`, `Card` return to `$0.00`).
- Navigating back from `PurchaseDetailView` pushed inside `Search` via tab tap keeps the Home navigation stack at root only if you tap `Home` twice or tap the back button; prefer tapping the navigation back button when returning from Search to Home.
