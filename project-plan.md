# bro-finance verification plan

Use a disposable USD ledger with zero opening balances for these checks. Start each example with a fresh ledger unless it refers to an earlier step. The [architecture guide](docs/architecture/overview.md) explains how the app calculates the expected values.

## Home · Split a dinner

From **Home → List**, tap **+** and choose **Expense**. Enter $100 using the bottom keypad (typing five digits, `10000`, produces `100.00`), step through **Note → Account** (Card) **→ Category** (expand **Food**, choose **Dinner**), and confirm **Date** stays on-demand on the 5-node stepper rail. Tap **More** on the rail to add the tag `trip`, then tap **Split**, add three friends, verify **Your share** ($25) and **Owed to you** ($75) in the summary tiles, and save an **Equal** split. Verify the saved expense renders in red with a leading `-` (`-$100.00`) on Home. Open the expense and check the unified **Split & Repayments** inset sub-cards (**Pending** pills, inline **+ Repay**, `…` → **Mark settled**, **Reopen**, and nested audit rows with inline **Undo**) and the compact metadata card (**Category**, **Account**, **Date**) directly above **Delete transaction**. Each row builds on the previous one.

| Action | Home spending | Still owed | Wallet balance |
| --- | ---: | ---: | ---: |
| Save the dinner | $100 | $75 | $0 |
| Record $10 from one friend into Wallet | $90 | $65 | $10 |
| Settle that friend’s remaining $15 | $90 | $50 | $10 |
| Reopen the share | $90 | $65 | $10 |
| Collect the remaining $15 and two full $25 shares into Wallet | $25 | $0 | $75 |

Card shows $100 owed throughout. Undo the last $25 repayment and verify that Wallet falls to $50, spending rises to $50 and $25 becomes outstanding again. If a repayment arrives in a later month, check the dinner month for the updated cost.

### Search, tags, Uncategorized and Calendar

1. With the dinner still in the ledger, move to a different month. **Owed to you** in List should still include the $25 share.
2. Open **Search** and enter `#trip`. Filter by **Income**, then **Expense**. Only the latter should return the dinner. Set the minimum amount to $100. The original charge qualifies and the spending total remains $50 after repayments.
3. Verify the dedicated **Uncategorized** filter chip in Search isolates uncategorized transactions (for example, quick Shortcut entries). Editing an uncategorized entry should open straight to the category picker.
4. Return to the dinner month, select **Calendar** and tap the dinner date. Check its daily totals and open the transaction to verify its tag. Use **Show all** to clear the day filter.

### Corrections and overpayments

- Record a partial payment via **+ Repay** and toggle **Settle remaining** when saving it. In the expense’s **Split & Repayments** card, use the inline **Reopen** pill and the friend’s `…` menu (**Mark settled**) to toggle the outstanding remainder without creating another credit.
- Edit the title, category or split after a payment. Keep friends with recorded repayments in the split. Undo their payments before removing them. Undo all repayments before changing the bill amount, paying account or date.
- On a separate $100 bill, record $110 in total repayments. The receiving accounts should gain $110. The bill contributes $0 to spending and $10 to income. A friend exceeding their own share alone does not trigger income.

## Receipts · Attachments and Gallery

1. In a new expense, tap the **Receipt** pill in the summary ribbon to expand the **Receipts** card and tap **+ Add**. Confirm all four sources (**Take Photo**, **Choose from Photos**, **Choose from Files**, **Scan Document**) appear, with hardware-dependent sources cleanly guarded on devices without a camera.
2. Attach an image or PDF, save the transaction and tap the receipt row in the detail **Receipt** card to open the dismissible preview with **Done** and share controls.
3. Open **Settings → Receipts Gallery** and check the Files path (`On My iPhone › bro-finance › Receipts`), total file count, storage size and `YYYY / MM` grouping.
4. Edit the transaction, attach a second receipt and tap **Cancel**. Verify the unsaved receipt file is deleted while the original saved receipt remains intact.

## Insights · Budgets, Savings Goals and Swift Charts

1. Add a $100 **Food** budget and a $200 overall budget. Record a $75 **Food/Dinner** expense this month. Check that the Food card shows **70%+** and the overall card shows $75 spent. The Food daily allowance divides the remaining $25 by the days left, including today.
2. Expand **Food** under **Spending breakdown**. Follow **Dinner** to the $75 transaction. Under **Settings → Categories**, rename Food and verify that its transaction and budget follow the new name. Hide a category or subcategory (**Show in entry tray** off or swipe **Hide**) and verify it disappears from the entry tray while past transactions remain untouched. Delete a subcategory used by a transaction with **Keep label on past transactions** left on (confirming historical labels stay intact) and delete another with it turned off (confirming reassignment to the chosen enabled category). Reorder categories and check the entry tray.
3. Add $125 income and transfer $10 between accounts. Home’s balance and Insights’ net cash flow should both be $50. Switch **Cash flow** between **6M** and **12M**. With only these entries, both periods should net $50.
4. Set **Settings → Month start day** to 25. Enter expenses on November 24 and 25. Check that Home’s List and Calendar, the budget cards and the chart breakdown put those dates in adjacent periods. The second period ends on December 24.

### Savings Goals and Overspend Guard

1. Record $500 income into Bank. In **Insights → Savings Goals**, create a $300 USD pot (`Japan Trip`) and top up $200 from Bank.
2. Confirm Bank’s real balance stays $500, **Reserved** is $200, **Available** is $300, Net Worth is unchanged and the pot movement (`Bank → Japan Trip`) appears on Home and Bank details without changing monthly spending or budgets.
3. Attempt to save a $350 expense on Bank. Confirm **Overspend Guard** prompts to release at least $50 from `Japan Trip`, then commits both the reserve release and the expense atomically.
4. Close the goal using **Release to respective accounts** (no transfers created) or **Release all funds to one account** (transfers created for other funding accounts) and confirm the closed goal renders in the 2-row completed/closed list.

## Accounts · Groups, Credit Cards, Loans, Investments, History and Currencies

Check that **Accounts** groups active accounts by type (`Cash`, `Banks`, `Wallets`, `Savings`, `Investments`, `Credit Cards`, `Loans`) with right-aligned base-currency subtotals. Verify the account editor offers all seven types plus **Include in totals**, optional **Opening Date** and **Show in Shortcuts** toggles. Add a $500 Investment and a Loan with $125 owed. Expect **Net worth** of $375, **Available** of $0 and **Debt** of $125. Use the toolbar **Reorder groups** (`⇅`) sheet to rearrange sections and **Edit** to reorder active accounts within a group, then relaunch to confirm persistence. Archive the investment: all three totals stay the same and the account disappears from new transaction choices. Unarchive it and check that it returns.

### Credit Cards, Trackable Loans and Transfer-as-Expense

1. Edit **Card** and set a $5,000 credit limit with **Due date** set to **Days after statement** (confirming **Statement day** enables automatically). Save and verify the segmented limit bar, **Available $5,000.00**, **Next statement** and **Next due date** appear in the card’s **Credit limit & cycle** card and row subtitle. Add a credit card installment plan and confirm pending installments appear as orange held limit and in the Accounts hero footer.
2. Create a **Loan** account with **Include in totals** turned off, **Interest calculation** set to **Reducing balance (Mortgage / EIR)**, original principal $100,000 and annual rate `4.20%` (also verify **Flat rate (Rule of 78)** previews fixed flat interest). Confirm **Net worth** and **Debt** ignore the excluded loan while its row displays `4.20%` and `Excl.`. Type `420` into the **Period** field (confirm the `(35 yr)` badge) and set **Auto-interest** to **Daily rest (÷ 365)** (a **Billing day** picker appears and the start date turns on). Open the loan, run **Sync Balance** to `$95,000.00` (confirming the hero balance updates to exactly `$95,000.00` with no unbilled accrual) and **Update Rate** to `4.50%` (confirming the rate badge updates). With **Auto-interest** active, the loan card shows `Billed … · Accrued (Nd) +…` once days have accrued and the next interest bill date.
3. Add a **Savings** account (`Emergency`), open **Settings → Transfer-Expense Setting**, enable **Emergency** and pick **Bills**. Record a $75 transfer from **Bank** to **Emergency**. Confirm Home spending increases by $75, the Home row shows `-$75.00` in red with **Bills**, Insights includes $75 under **Bills**, and Transaction Detail’s metadata card displays **From**, **To** and **Counted as: Expense · Bills**.

### Investment Returns

1. Open the $500 Investment account under **Section("Investments")** and tap **Update Value**.
2. Log a new value of $550 (or `+10%` via **Return %**). Confirm total gain is +$50, Net Worth rises by +$50, monthly spending/income/budgets stay unchanged and the **Monthly / Yearly** bar chart renders the gain.
3. Transfer $100 from Bank to the Investment account. Confirm the transfer increases invested balance to $650 without changing the +$50 investment gain.

### Net Worth & Account Balance History

1. Tap the top **Accounts** hero card (no trailing chevron) to open **Net Worth History**, or open an account and tap its hero card for single-account history.
2. Switch granularity via the toolbar **W / M / Y** menu, drag horizontally across the area chart to scrub values, step with `<` / `>` across periods and toggle between **Categories** and **Transactions**.
3. Turn on **Hide balances** and confirm chart headlines, Y-axis values and VoiceOver labels remain masked.

### Cross-currency transactions

1. Record **Income** and verify that the receiving balance and monthly income both increase.
2. Create a EUR bank account with a €5 opening balance. Under **Settings → Currency & Exchange Rates**, set 1 EUR to 1.10 USD with USD as the base. A €10 expense from that account should contribute $11 to the monthly summary.
3. Transfer $11 to the EUR account for €10. Check both account balances and verify that spending and income stay unchanged.
4. Split a $44 Card expense equally with one friend. In **Split & Repayments**, tap **+ Repay** on that friend’s **Pending** sub-card, tap **Received in** to pick the EUR account from the shared account tray, then tap **Edit FX** to open the FX tray. Try an **Exchange Rate** of `0.90` EUR per USD, then tap **Credited Amount**, enter `€20` directly and check that the rate updates. Save and relaunch. The friend’s pill should read **Paid**, the inline audit row should list `€20` (`$22`) with an **Undo** pill and the EUR account should show €25. Tap **Undo** on the repayment and verify that the balance returns to €5 and the share returns to **Pending**.
5. Search the EUR account’s activity, then delete it. Verify that both Net worth and Available fall by $5.50, its name remains on saved transactions and new account selections exclude it. The last active account cannot be deleted or archived.

## Settings · Recurring & Installments

1. Start a $45 expense due today. Tap **More → Rep/Inst.**, select **Installment**, choose three monthly payments and leave **Auto-post** off. Saving should add a **Due now** entry to Home’s Due Queue with no expense posted yet.
2. Select **Confirm → Post**. Check for one $45 charge and two installments left under **Settings → Recurring & Installments**. Deleting the schedule should leave that charge in place.
3. Create another plan due today and choose **Skip**. Verify that the next due date advances, the installment count stays unchanged and spending stays at $45.
4. Create a repeating expense due today with **Auto-post** on. Reopen the unlocked app and check that exactly one transaction exists for that occurrence. Archive the account and check that the plan pauses.

## Settings · Appearance, Shortcuts, Privacy, Backup and Developer

Use a normal launch without `BRO_FINANCE_TEST_LEDGER` for device preferences and floating controls. Before checking backups, add a transaction with a receipt, a savings goal, an investment valuation, a budget and a future schedule to a disposable ledger.

- **Appearance** — Open **Settings → Appearance**, switch between **System**, **Light** and **Dark** modes and pick presets (**Evergreen**, **Ocean**, **Indigo**, **Ember**, **Rose**, **Graphite**). Confirm accent buttons, hero cards and the lock screen update live and persist across relaunch.
- **Shortcuts** — Open **Settings → Shortcuts**, inspect the **Open Shortcuts** button, the 2 ready-made shortcuts and the 4 Action Catalog cards. Choose a Default Shortcut Account, then disable that account’s Shortcuts toggle and verify Default resets to **Ask Each Time**.
- **Privacy** — Tap the eye on Home. Check **Hide balances** in Settings, masked amounts in Accounts, Insights, Balance History and Receipts Gallery, and the “Hidden amount” accessibility label. Turn masking off from Insights. On a configured iPhone, enable **Face ID / Passcode lock**, background the app and return. Cancel authentication, verify the ledger stays locked and retry **Unlock**.
- **Data & Backup** — Tap **Export Backup** (produces `.zip` with `ledger.json` + `Receipts/`) and **Export Transactions (CSV)** with balances hidden. Check that the files contain actual unmasked amounts. Cancel a restore (confirm staged temp files are cleaned up), then try importing the CSV and verify neither changes the ledger or existing receipts. Run **Clear transactions** and verify transactions, receipts, goal allocations/movements and valuations are removed while active goals, accounts, budgets and schedules stay. Restore the `.zip` backup (and verify plain `.json` v1/v2 and Money Manager `.mmbak` SQLite 3 restores work too, along with `python3 scripts/convert_mmbak.py <backup.mmbak>`), review the entity counts and confirm both ledger data and receipt files return. **Reset all data** requires two confirmations, removes receipt files and restores the four default accounts.
- **Developer & Version** — On a fresh Release install, verify **Style Debug overlay** is off, zero floating style button appears and the bottom Settings footer reads `bro-finance v0.4.1 (build 10)`. Turn Style Debug on, open the panel, change a style and tap **Reset**. The panel stays open. Relaunch and verify the button returns with the panel closed, then disable it again.

## Automated checks

Use [scripts/check.sh](scripts/check.sh) with an iOS 26+ iPhone simulator. Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests, `./scripts/check.sh` for the full Debug suite and `./scripts/check.sh -configuration Release` for the full Release suite, keeping UI tests sequential on one simulator. See [FinanceUITests.swift](tests/AppUITests/FinanceUITests.swift) for the scripted flows.
