# bro-finance verification plan

Use a fresh USD ledger with zero opening balances for the dinner example. Each row builds on the previous one. The [architecture guide](docs/architecture/overview.md) explains how the app calculates these values.

## Enter and split an expense

From **Home**, tap **+** and choose **Expense**. Enter $100 on Card using the bottom keypad. Check that typing five digits, `10000`, produces `100.00`. Expand a category in the three-column grid and select a subcategory. Tap **Split this bill**, add three friends and save an equal split.

| Action | Home spending | Still owed | Wallet balance |
| --- | ---: | ---: | ---: |
| Save the dinner | $100 | $75 | $0 |
| Record $10 from one friend into Wallet | $90 | $65 | $10 |
| Settle that friend’s remaining $15 | $90 | $50 | $10 |
| Reopen the share | $90 | $65 | $10 |
| Collect the remaining $15 and two full $25 shares into Wallet | $25 | $0 | $75 |

Card stays at −$100 throughout. Undo the last $25 repayment and verify that Wallet falls to $50, spending rises to $50 and $25 becomes outstanding again. If a repayment arrives in a later month, check the dinner month for the updated cost.

## Check split corrections and overpayments

- Record a partial payment and choose **Settle remaining** when saving it. In the expense details, use **Reopen** and **Settle** to toggle the outstanding remainder without creating another credit.
- Edit the title, category or split after a payment. Keep friends with recorded repayments in the split. Undo their payments before removing them. Undo all repayments before changing the bill amount, paying account or date.
- On a separate $100 bill, record $110 in total repayments. The receiving accounts should gain $110. The bill contributes $0 to spending and $10 to income. A friend exceeding their own share alone does not trigger income.

## Check accounts and currencies

1. Record **Income** and verify that the receiving balance and monthly income both increase.
2. Create a EUR account. Under **Settings → Currency & Exchange Rates**, set 1 EUR to 1.10 USD with USD as the base. A €10 expense should contribute $11 to the monthly summary.
3. Transfer $11 to the EUR account for €10. Check both account balances and verify that spending and income stay unchanged.
4. Collect a $22 share into the EUR account. Try a rate of 0.90 EUR per USD, then enter €20 directly and check that the rate updates. Save and relaunch. The share should be paid in full and the account should retain the €20 credit. Undo the repayment and verify both sides reverse.
5. Delete an account with activity. Check that its history remains on saved transactions and that new account selections exclude it. The last active account cannot be deleted.

## Automated checks

Use [scripts/check.sh](scripts/check.sh) with an iOS 26+ iPhone simulator. Run `./scripts/check.sh -only-testing:BroFinanceTests` for unit tests. Run `./scripts/check.sh` for the full suite, keeping UI tests sequential on one simulator. See [FinanceUITests.swift](tests/AppUITests/FinanceUITests.swift) for the scripted flows.
