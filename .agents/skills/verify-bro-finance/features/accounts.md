# Accounts & balance history

Accounts lets a user create liquid, investment, credit card, and loan accounts, archive accounts without losing net worth history, exclude accounts from totals, and inspect 12-period Net Worth and single-account Balance History charts across `W / M / Y` granularities.

## Sub-features

- `accounts-create` adds Investment, Loan, or Credit Card accounts with opening balances and updates Net worth, Available, and Debt hero metrics.
- `accounts-archive` archives an account via swipe action while keeping it in net worth totals and removing it from new-transaction account pickers.
- `accounts-loan-sync` configures a loan and posts a dated **Loan balance sync** adjustment without affecting monthly spending.
- `accounts-history` opens combined **Net Worth History** and single-account history, switching `W / M / Y` granularity, metric chips, and Categories/Transactions tabs.

## How to get to it (user POV)

- Select the **Accounts** tab (`tab Accounts`).
- Tap the bottom-right floating `+` (`accounts.add`) to create a new account.
- Tap the top **Net worth** hero card (`accounts.summary`) to open **Net Worth History**.
- Tap any account row (`accounts.<Name>`) to open **Account Detail**, then tap **Edit** (`account.edit`), **Sync Balance** (`loan.syncBalance` for loans), or its hero card (`account.hero`) for single-account history.

## Driving it with control-bro-finance

Preconditions:

- `"$CONTROL" doctor` reports `"healthy": true` on a clean baseline ledger (`Bank`, `Wallet`, `Cash`, `Card` all at `$0.00`).

- **Create an Investment and a Loan account.** Switch to **Accounts** and add `Portfolio` (`Investment`, `$500.00`) and `Mortgage` (`Loan`, `$125.00`). Run `"$CONTROL" tab Accounts`, `"$CONTROL" tap --id accounts.add`, `"$CONTROL" type --id account.name --value "Portfolio"`, `"$CONTROL" tap --id account.type`, `"$CONTROL" tap --label "Investment"`, `"$CONTROL" tap --id account.opening --scroll up`, `"$CONTROL" digits C50000 --ok`, `"$CONTROL" tap --id account.save`, and `"$CONTROL" wait --id accounts.Portfolio`. Repeat for `Mortgage`: `"$CONTROL" tap --id accounts.add`, `"$CONTROL" type --id account.name --value "Mortgage"`, `"$CONTROL" tap --id account.type`, `"$CONTROL" tap --label "Loan"`, `"$CONTROL" tap --id account.opening --scroll up`, `"$CONTROL" digits C12500 --ok`, `"$CONTROL" tap --id account.save`, and `"$CONTROL" wait --id accounts.Mortgage`.
- **Verify Net Worth summary.** Scroll to the top hero card and check metrics. Run `"$CONTROL" text --id accounts.summary --scroll down`. Its label contains `Net worth`, `$375.00`, `Available`, `$0.00`, `Debt`, and `$125.00`. Capture `"$CONTROL" screenshot --out accounts/01-accounts-summary.png`.
- **Archive an account.** Swipe left on `Portfolio` and tap Archive. Run `"$CONTROL" swipe --direction left --id accounts.Portfolio` and `"$CONTROL" tap --id accounts.archive.Portfolio`. Verify `"$CONTROL" wait --label "Archived"` and confirm `accounts.summary` still contains `$375.00`. Confirm `Portfolio` no longer appears in the new-transaction account tray: `"$CONTROL" tab Home`, `"$CONTROL" tap --id home.add`, `"$CONTROL" tap --id tray.field.account`, `"$CONTROL" wait --id tray.account.Mortgage`, `"$CONTROL" wait --id tray.account.Portfolio --gone`, `"$CONTROL" tap --id expense.cancel`.
- **Open Net Worth History and switch controls.** Return to **Accounts** and tap the Net worth hero card. Run `"$CONTROL" tab Accounts`, `"$CONTROL" tap --id accounts.summary --scroll down`, `"$CONTROL" wait --id history.headlineValue`, and `"$CONTROL" wait --id history.chart`. Switch granularity and metrics: `"$CONTROL" tap --id history.granularityMenu`, `"$CONTROL" tap --id history.granularity.week`, `"$CONTROL" tap --id history.granularityMenu`, `"$CONTROL" tap --id history.granularity.month`, `"$CONTROL" tap --id history.metric.debt`, `"$CONTROL" tap --id history.metric.netWorth`.
- **Proof.** Capture Net Worth History screenshot, accessibility tree, and persisted accounts JSON. Run `"$CONTROL" screenshot --out accounts/02-net-worth-history.png`, `"$CONTROL" tree --out accounts/02-net-worth-history.tree.txt`, and `"$CONTROL" inspect-ledger --out accounts/02-ledger.json`.

## Gotchas

- Liability opening balances (`Credit card`, `Loan`) are entered as positive numbers in `account.opening` (e.g. `12500` for `$125.00` owed) and stored as negative `opening_cents` (`-12500`) in `ledger.json`.
- Account names must be unique (case-insensitive) across all non-deleted accounts.
- Normal liquid accounts (`Cash`, `Bank`, `Wallet`, `Savings`) intentionally do not show `loan.syncBalance` or any reconcile button.
- After archiving an account, scroll down if the **Archived** section is below the viewport fold.
