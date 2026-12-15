# bro-finance verification plan

Use a disposable USD ledger with zero opening balances for these checks. Start each example with a fresh ledger unless it refers to an earlier step. The [architecture guide](docs/architecture/overview.md) explains how the app calculates the expected values.

## Home · Split a dinner

From **Home → List**, tap **+** and choose **Expense**. Enter $100 on Card using the bottom keypad. Check that typing five digits, `10000`, produces `100.00`. Expand **Food**, choose **Dinner** and add the tag `trip`. Tap **Split this bill**, add three friends and save an equal split. Each row builds on the previous one.

| Action | Home spending | Still owed | Wallet balance |
| --- | ---: | ---: | ---: |
| Save the dinner | $100 | $75 | $0 |
| Record $10 from one friend into Wallet | $90 | $65 | $10 |
| Settle that friend’s remaining $15 | $90 | $50 | $10 |
| Reopen the share | $90 | $65 | $10 |
| Collect the remaining $15 and two full $25 shares into Wallet | $25 | $0 | $75 |

Card shows $100 owed throughout. Undo the last $25 repayment and verify that Wallet falls to $50, spending rises to $50 and $25 becomes outstanding again. If a repayment arrives in a later month, check the dinner month for the updated cost.

### Search, tags and Calendar

1. With the dinner still in the ledger, move to a different month. **Owed to you** in List should still include the $25 share.
2. Open **Search** and enter `#trip`. Filter by **Income**, then **Expense**. Only the latter should return the dinner. Set the minimum amount to $100. The original charge qualifies and the spending total remains $50 after repayments.
3. Return to the dinner month, select **Calendar** and tap the dinner date. Check its daily totals and open the transaction to verify its tag. Use **Show all** to clear the day filter.

### Corrections and overpayments

- Record a partial payment and choose **Settle remaining** when saving it. In the expense details, use **Reopen** and **Settle** to toggle the outstanding remainder without creating another credit.
- Edit the title, category or split after a payment. Keep friends with recorded repayments in the split. Undo their payments before removing them. Undo all repayments before changing the bill amount, paying account or date.
- On a separate $100 bill, record $110 in total repayments. The receiving accounts should gain $110. The bill contributes $0 to spending and $10 to income. A friend exceeding their own share alone does not trigger income.

## Insights · Budgets and Swift Charts

1. Add a $100 **Food** budget and a $200 overall budget. Record a $75 **Food/Dinner** expense this month. Check that the Food card shows **70%+** and the overall card shows $75 spent. The Food daily allowance divides the remaining $25 by the days left, including today.
2. Expand **Food** under **Spending breakdown**. Follow **Dinner** to the $75 transaction. Under **Settings → Categories**, rename Food and verify that its transaction and budget follow the new name. Reorder the categories and check the entry tray.
3. Add $125 income and transfer $10 between accounts. Home’s balance and Insights’ net cash flow should both be $50. Switch **Cash flow** between **6M** and **12M**. With only these entries, both periods should net $50.
4. Set **Settings → Month start day** to 25. Enter expenses on November 24 and 25. Check that Home’s List and Calendar, the budget cards and the chart breakdown put those dates in adjacent periods. The second period ends on December 24.

## Accounts · Balances, history and currencies

Check that the account editor offers Bank, Wallet, Cash, Savings, Investment, Credit card and Loan. Add a $500 Investment and a Loan with $125 owed. Expect **Net worth** of $375, **Available** of $0 and **Debt** of $125. Use **Edit** to reorder active accounts and relaunch to check the order. Archive the investment. All three totals should stay the same and the account should disappear from new transaction choices. Unarchive it and check that it returns.

### Cross-currency transactions

1. Record **Income** and verify that the receiving balance and monthly income both increase.
2. Create a EUR bank account with a €5 opening balance. Under **Settings → Currency & Exchange Rates**, set 1 EUR to 1.10 USD with USD as the base. A €10 expense from that account should contribute $11 to the monthly summary.
3. Transfer $11 to the EUR account for €10. Check both account balances and verify that spending and income stay unchanged.
4. Split a $44 Card expense equally with one friend. Collect their $22 share into the EUR account. Try a rate of 0.90 EUR per USD, then enter €20 directly and check that the rate updates. Save and relaunch. The share should be paid in full and the account should show €25. Undo the repayment and verify that the balance returns to €5 and the debt reopens.
5. Search the EUR account’s activity, then delete it. Verify that both Net worth and Available fall by $5.50, its name remains on saved transactions and new account selections exclude it. The last active account cannot be deleted or archived.

## Settings · Recurring & Installments

1. Start a $45 expense due today. Tap **Rep/Inst.**, select **Installment**, choose three monthly payments and leave **Auto-post** off. Saving should add a **Due now** entry to Home’s Due Queue with no expense posted yet.
2. Select **Confirm → Post**. Check for one $45 charge and two installments left under **Settings → Recurring & Installments**. Deleting the schedule should leave that charge in place.
3. Create another plan due today and choose **Skip**. Verify that the next due date advances, the installment count stays unchanged and spending stays at $45.
4. Create a repeating expense due today with **Auto-post** on. Reopen the unlocked app and check that exactly one transaction exists for that occurrence. Archive the account and check that the plan pauses.

## Settings · Privacy, Data & Backup and Developer

Use a normal launch without `BRO_FINANCE_TEST_LEDGER` for device preferences and floating controls. Before checking backups, add a transaction, a budget and a future schedule to a disposable ledger.

- **Privacy** — Tap the eye on Home. Check **Hide balances** in Settings, masked amounts in Accounts and Insights, and the “Hidden amount” accessibility label. Turn masking off from Insights. On a configured iPhone, enable **Face ID / Passcode lock**, background the app and return. Cancel authentication, verify the ledger stays locked and retry **Unlock**.
- **Data & Backup** — Export both JSON and CSV with balances hidden. Check that the files contain the actual amounts. Both export and import use `UIDocumentPickerViewController` with `asCopy: true`. Cancel a restore, then try the CSV and verify that neither changes the ledger. Clear transactions and check that accounts, budgets and schedules remain. Restore the JSON, review the counts and confirm that the original transactions return. **Reset all data** requires two confirmations and restores the four default accounts.
- **Developer** — On a fresh Release install, verify that **Style Debug overlay** is off and no floating style button appears. Turn it on, open the panel, change a style and tap **Reset**. The panel should stay open. Relaunch and check that the button returns with the panel closed. Open the panel, dock it at the top and turn the setting off. Re-enable it to verify that the panel stays closed, then switch it off again.

## Automated checks

Use [scripts/check.sh](scripts/check.sh) with an iOS 26+ iPhone simulator. Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests. Run `./scripts/check.sh` for the full suite, keeping UI tests sequential on one simulator. See [FinanceUITests.swift](tests/AppUITests/FinanceUITests.swift) for the scripted flows.
