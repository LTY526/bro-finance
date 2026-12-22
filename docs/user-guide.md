# bro-finance User Guide

bro-finance is a local-first, iPhone-only ledger for iOS 26 and later. Track spending across currencies, split bills, plan recurring transactions, monitor credit card limits and loans, reserve savings goals, track investment returns, attach receipts, explore balance history, restore Money Manager (`.mmbak`) backups, and log expenses with Apple Shortcuts.

- [Explore the four tabs](#explore-the-four-tabs)
- [Record a transaction](#record-a-transaction)
- [Split a dinner](#split-a-dinner)
- [Accounts, credit cards, loans, goals and history](#accounts-credit-cards-loans-goals-and-history)
- [Apple Shortcuts](#apple-shortcuts)
- [Configure your ledger in Settings](#configure-your-ledger-in-settings)
- [Back up your data](#back-up-your-data)

## Explore the four tabs

| Tab | What you can do |
| --- | --- |
| **Home** | Review **Due now** and **Upcoming** scheduled items, unpaid shares, date-grouped transactions (with red `-` expense amounts), repayment feed rows, and savings goal movements across months in **List**, or tap a day in **Calendar**. **Search** finds entries by title, tag, account, friend, or **Uncategorized** status. Tap the eye to hide balances. |
| **Insights** | Set monthly **Budgets** overall or by expense category, manage multi-account **Savings Goals** in a 2-column pot grid, check your daily allowance, and inspect **Income** and **Spending** category breakdowns and 6- or 12-month cash flow charts (including transfers counted as expenses). |
| **Accounts** | Review **Net worth**, **Available**, **Debt**, and pending card installments in your base currency across grouped, reorderable account sections with per-group subtotals. Track **Credit Card** limits and billing cycles, 3-mode **Loans** (`Simple`, `Reducing balance` with optional daily/monthly-rest **Auto-interest**, `Flat rate / Rule of 78`), **Investments** with dated valuations, and **Net Worth / Account Balance History**. Tap **+** inside an account's detail view to log a transaction pre-filled with that account. |
| **Settings** | Manage hideable and non-destructive categories, schedules, **Transfer-Expense Setting**, currencies & live/historical FX rates, **Appearance** (theme-reactive System/Light/Dark surfaces and 6 theme presets), **Receipts Gallery**, **Shortcuts**, reporting periods, privacy, **Auto Backups**, **Audit Log**, ZIP/JSON/`.mmbak` backups, and developer controls. |

The seven account types are Cash, Bank, Wallet, Savings, Investment, Credit card, and Loan. **Available** includes the first four liquid types (minus active savings goal reserves). **Debt** totals amounts owed on credit cards and loans. Turning off **Include in totals** keeps an account visible in your list while excluding it from Net worth, Available, Debt, group subtotals, and aggregate Net Worth History. Deleting an account removes it from totals while keeping its transaction history.

## Record a transaction

On **Home** (or from an **Account Detail** screen), tap **+** to record an **Expense**, **Income**, or **Transfer**. The transaction composer pairs a compact transaction form and calendar date picker with the universal custom ATM/POS cent keypad starting at `0.00` (type `1`, `2`, `3` to enter `1.23`), inline notes, account/category trays, tags, and bidirectional foreign currency conversion (enter the rate to calculate the converted amount, or enter the converted amount to derive the rate).

- **Receipts** — Expand the **Receipts** card to attach images or PDFs directly from **Take Photo**, **Choose from Photos**, **Choose from Files**, or **Scan Document**. Photos are downscaled and JPEG-compressed; PDFs stay raw. Files are saved under **On My iPhone › bro-finance › Receipts/YYYY/MM/** and can be browsed in **Settings → Receipts Gallery**.
- **Schedules** — Use **Rep/Inst.** on a new entry to schedule recurring transactions or installments. Home lists overdue and due-today items under **Due now**, plus upcoming occurrences under **Upcoming**. With auto-post off, choose **Confirm → Post** to record a payment or **Skip** to advance the date without using an installment.
- **Overspend Guard** — If an expense or outgoing transfer would drop a liquid account below its reserved savings goal funds, bro-finance prompts you to choose which pots to release before saving.

## Split a dinner

Enter a $100 expense on Card, open **Split**, and add three friends. The split sheet summarizes **Your share** and **Owed to you** above inset participant cards: **Equal** assigns $25 to each person including you, while **Custom** lets you tap each friend to enter individual shares on the shared calculator tray.

Card takes the full $100 charge. Home initially shows $100 spent and $75 to collect. Open the expense to view the unified **Split & Repayments** card (with a compact **Category / Account / Date** metadata card above **Delete transaction**), where each friend appears as an inset sub-card with **Pending**, **Settled**, or **Paid** status pills, inline **+ Repay** (opening the repayment sheet with the shared calculator, account grid, date, and FX trays), **Mark settled** / **Reopen** actions, and nested repayment audit rows with inline **Undo**. Recorded repayments also appear as dedicated feed rows on **Home**. If a friend pays $10 into Wallet, Home shows $90 spent and $65 to collect. You can settle that friend’s remaining $15 or reopen it later; neither action moves money. Once all three friends have paid $25 each, your out-of-pocket cost is $25.

## Accounts, credit cards, loans, goals and history

- **Grouped & Reorderable Accounts** — Accounts are grouped by type with right-aligned base-currency subtotals. Use the toolbar **Reorder groups** (`⇅`) button to arrange section order, **Edit** to reorder accounts within a group, and **Include in totals** in each account’s editor to include or exclude it from aggregate totals.
- **Credit Cards** — Configure a credit limit, statement day, and due date (**Day of month** or **Days after statement**) in the account editor. Accounts and card detail views display a segmented utilization bar showing used balance, pending installment holds, and available limit alongside next statement and due dates.
- **Trackable Loans** — Choose **Simple balance**, **Reducing balance (Mortgage / EIR)**, or **Flat rate (Rule of 78)** in the loan editor for live monthly instalment, principal vs. interest split, and payoff estimates. Set the loan **Period** by typing any number of months (1–600, with a live years badge). For reducing-balance loans, turn on **Auto-interest** (**Daily rest (÷ 365)** or **Monthly rest (÷ 12)**) and pick a **Billing day** (1–31; day 31 bills on the last day of shorter months): interest accrues automatically from the start date or last sync, is added to the loan on each billing day, and the loan card shows **Billed** principal plus **Accrued (Nd)** unbilled interest and the next interest bill. Use **Sync Balance** to re-anchor the tracked balance to your bank statement—each sync records a dated **Loan balance sync** adjustment entry in the loan's activity list instead of rewriting your opening balance, keeping historical balance charts accurate without counting toward monthly spending (re-syncing the same figure is idempotent). Use **Update Rate** to record interest-rate revisions that apply from their effective day.
- **Transfer-as-Expense** — Enable **Count transfers in as expense** on any Savings, Investment, or Loan account (under **Settings → Transfer-Expense Setting** or the account editor) and pick an expense category. Transfers into that account count toward Home spending, Insights breakdowns, cash flow, and matching budgets (and display **Counted as** in Transaction Detail); transfers back out count as income.
- **Savings Goals** — Virtual multi-account pots reserve funds across active liquid accounts sharing the goal’s currency without changing account balances or net worth. Top up and Withdraw movements appear in Home and Account Details with single-tap Undo/Delete. Closing or cancelling a goal either unlocks funds back to their source accounts or consolidates them into one chosen account.
- **Investments** — Investment accounts appear in the **Investments** group with a portfolio summary row. Log dated valuation snapshots at any time using either **New value** or **Return %**; deposits and withdrawals stay regular transfers so capital flows are never miscounted as profit. Valuations update investment balances and Net Worth History without affecting monthly income, spending, or budgets.
- **Balance History** — Tap the Accounts hero card for combined **Net Worth History** or open an account and tap its hero card for single-account history. Drag horizontally to scrub the 12-period sliding area chart, step across multi-year periods, switch **W / M / Y** granularity, and inspect each period’s **Categories** and **Transactions**.

## Apple Shortcuts

bro-finance exposes four App Intents (**Log Transaction**, **Open Add Transaction**, **Get Account Balance**, **Contribute to Savings Goal**) and two ready-made App Shortcuts (**Quick Expense** and **Add Transaction**).

- Configure **Default Shortcut Account** (`Ask Each Time` or a specific enabled account) and per-account visibility under **Settings → Shortcuts** (or in each account’s editor).
- Entries logged without a category land as **Uncategorized**, count toward monthly spending and overall budgets, can be filtered in Search, and open straight to the category picker on edit.
- **Get Account Balance** enforces privacy: it refuses to return balances when **Face ID / Passcode lock** or **Hide balances** is enabled.

## Configure your ledger in Settings

- **Categories** lets you add, rename, reorder, hide (**Show in entry tray** / swipe **Hide** & **Enable**), and delete expense and income categories and subcategories. Deleting defaults to **Keep label on past transactions** so historical entries retain their original labels unless you opt to reassign them.
- **Recurring & Installments** manages repeating transactions, installment counts, optional reminders, and auto-posting when the app is open and unlocked.
- **Transfer-Expense Setting** configures which Savings, Investment, and Loan accounts count incoming transfers as expenses and which expense category they use.
- **Currency & Exchange Rates** sets the reporting currency, **Past reports** currency mode (**Transaction date rate** by default so past Home/Insights/Budget totals stay frozen when rates change, or **Current rate** to revalue past totals live while Transaction Detail still shows the historical day's converted reference), optional **Auto-update rates** (**Off** by default, or **Daily** / **Weekly** via the free keyless Frankfurter API with an **Update now** button), and manual per-currency rates (manually edited rates stay **Pinned** during auto-sync until you reset them). **Month start day** accepts 1–28. Choosing 25 groups November 25 through December 24 together on Home and in Insights.
- **Appearance** lets you switch **System / Light / Dark** mode and pick from six coordinated theme presets (**Evergreen**, **Ocean**, **Indigo**, **Ember**, **Rose**, **Graphite**) with theme-reactive Dark and Light surfaces.
- **Receipts Gallery** summarizes storage usage, groups receipts by `YYYY / MM`, and handles files removed externally in the iOS Files app.
- **Privacy** offers **Face ID / Passcode lock** and **Hide balances**. The eye buttons on Home and Insights control the same masking preference.
- **Developer → Style Debug overlay** is off by default, including in Release builds. Enable it to adjust colors, typography, and spacing. Reset restores the style values and leaves the panel open.

## Back up your data

The app saves `ledger.json` (schema v3, automatically preserving a permanent `ledger.pre-v3.json` safety copy when upgrading from v0.5.0) and an append-only `audit-log.jsonl` sidecar in its local Application Support directory, and receipt files in `Documents/Receipts/YYYY/MM/` (visible in the iOS Files app). Removing the app can delete local data.

- **Auto Backups** (**Settings → Data & Backup → Auto Backups**) automatically saves compact JSON recovery snapshots on app launch and backgrounding whenever your ledger changes (deduplicated by content hash so idle days never waste retention slots). Configure **Frequency** (`Off`, `Daily`, `Weekly`), **Retention** (`Last 7`, `Last 14`, `Last 30`), or turn on **Also mirror to Files** (off by default) to copy snapshots into `Files › On My iPhone › bro-finance › AutoBackups/`. Even when auto-backups are off, bro-finance always saves a protected safety snapshot (**Before restore**, **Before clear**, **Before reset**) before any destructive action.
- **Audit Log** (**Settings → Data & Backup → Audit Log**) shows a searchable, filterable history of all transaction, account, loan, FX, and backup changes (automatically masking amounts when **Hide balances** is on), and every Transaction Detail view includes a collapsible **Change History** section.
- Under **Settings → Data & Backup**, tap **Export Backup** to export a portable `.zip` bundle (`bro-finance-backup-YYYY-MM-DD.zip`) containing schema v3 `ledger.json`, `audit-log.jsonl`, and all existing receipt files.
- **Restore Backup** auto-detects and validates `.zip` bundles (atomically restoring ledger, receipts, and audit log with full rollback on failure), plain `.json` ledger backups (including schema v1 and v2 backups), and Realbyte Money Manager `.mmbak` SQLite 3 backups directly on-device with cent-exact balance parity checks. For offline inspection or conversion to JSON, run `python3 scripts/convert_mmbak.py <backup.mmbak>`.
- **Export Transactions (CSV)** produces a spreadsheet-friendly CSV export (export-only).
- All exports include **unmasked amounts**, even when balances are hidden. Keep the files private. Import and export use `UIDocumentPickerViewController` with `asCopy: true`.
