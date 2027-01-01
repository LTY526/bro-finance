# Transactions

Transactions let a user log Expense, Income, and Transfer entries using the universal cent keypad and inline trays, inspect or edit saved entries from Transaction Detail, delete unencumbered entries, and keep totals accurate across restarts.

## Sub-features

- `txn-expense-create` creates an expense with amount, account, subcategory, and note, updating Home spending and account balance.
- `txn-income-transfer` records income and an account-to-account transfer without counting the transfer as spending.
- `txn-edit-delete` edits an existing transaction from Transaction Detail and deletes it cleanly.
- `txn-persist` preserves saved transactions and totals across a cold app relaunch.

## How to get to it (user POV)

- Tap the bottom-right floating `+` (`Add transaction`) button on the **Home** tab.
- Open any account from the **Accounts** tab and tap `+` inside Account Detail (prefills that account).
- Tap any transaction row on **Home**, **Search**, or **Account Detail**, then tap **Edit** in the navigation bar to modify it or scroll to **Delete transaction**.

## Driving it with control-bro-finance

Preconditions:

- `"$CONTROL" doctor` reports `"healthy": true` on a clean baseline ledger (`home.spent` is `$0.00`, default accounts `Bank`, `Wallet`, `Cash`, `Card` exist).

- **Open composer.** Tap the Home floating `+` button. Run `"$CONTROL" tap --id home.add` and `"$CONTROL" wait --id calc.key.1`. The Add transaction sheet opens with the cent calculator tray active (`tray.field.amount` displays `0.00`).
- **Enter expense amount.** Type `$42.50` and advance to Account. Run `"$CONTROL" digits 4250 --ok` and `"$CONTROL" wait --id tray.account.Wallet`. The account grid appears.
- **Choose account, category, and note.** Select `Wallet`, then `Food` -> `Dinner`, then enter a note. Run `"$CONTROL" tap --id tray.account.Wallet`, `"$CONTROL" tap --id tray.category.Food`, `"$CONTROL" tap --id tray.subcategory.Dinner`, `"$CONTROL" type --id tray.field.note --value "Coffee run"`, and `"$CONTROL" tap --id keyboard.done`. Capture the populated composer with `"$CONTROL" screenshot --out transactions/01-composer.png`.
- **Save expense.** Tap **Save**. Run `"$CONTROL" tap --id expense.save`, `"$CONTROL" wait --id home.spent --label-equals '$42.50'`, and `"$CONTROL" wait --id home.expense.0 --label-contains "Coffee run"`. Home shows `$42.50` spent and the `Coffee run` row on `Wallet`.
- **Verify disk side effect and cold persistence.** Inspect the isolated ledger and cold-relaunch the app. Run `"$CONTROL" inspect-ledger --out transactions/02-after-expense.json`, `"$CONTROL" relaunch`, and `"$CONTROL" wait --id home.spent --label-equals '$42.50'`. The JSON contains one `expense` purchase (`total_cents: 4250`, `title: "Coffee run"`, `category: "Food/Dinner"`) plus a `Transaction created` audit-log entry, and Home still shows `$42.50` after restart.
- **Record income and transfer.** Log `$500.00` Income into `Bank` and a `$120.00` Transfer from `Bank` to `Wallet`. Run `"$CONTROL" tap --id home.add`, `"$CONTROL" tap --predicate 'type == "XCUIElementTypeButton" AND label == "Income"'`, `"$CONTROL" tap --id tray.field.account`, `"$CONTROL" tap --id tray.account.Bank`, `"$CONTROL" tap --id tray.field.amount`, `"$CONTROL" digits 50000`, `"$CONTROL" type --id tray.field.note --value "Paycheck"`, `"$CONTROL" tap --id keyboard.done`, `"$CONTROL" tap --id expense.save`, and `"$CONTROL" wait --id home.income --label-equals '$500.00'`. Then log the transfer: `"$CONTROL" tap --id home.add`, `"$CONTROL" tap --predicate 'type == "XCUIElementTypeButton" AND label == "Transfer"'`, `"$CONTROL" tap --id tray.field.from`, `"$CONTROL" tap --id tray.account.Bank`, `"$CONTROL" tap --id tray.account.Wallet`, `"$CONTROL" tap --id tray.field.amount`, `"$CONTROL" digits 12000`, `"$CONTROL" type --id tray.field.note --value "ATM withdrawal"`, `"$CONTROL" tap --id keyboard.done`, `"$CONTROL" tap --id expense.save`. Run `"$CONTROL" tab Accounts` and verify `"$CONTROL" wait --id accounts.Bank --label-contains '$380.00'` and `"$CONTROL" wait --id accounts.Wallet --label-contains '$77.50'`.
- **Edit and delete from detail.** Return to Home, open the top transaction, edit its note, then delete it. Run `"$CONTROL" tab Home`, `"$CONTROL" tap --id home.expense.0`, `"$CONTROL" wait --id detail.edit`, `"$CONTROL" tap --id detail.edit`, `"$CONTROL" type --id tray.field.note --value "Updated note" --clear`, `"$CONTROL" tap --id keyboard.done`, `"$CONTROL" tap --id expense.save`, `"$CONTROL" wait --contains "Updated note"`. Delete it with `"$CONTROL" tap --id detail.delete --scroll up` and `"$CONTROL" tap --type XCUIElementTypeButton --id detail.deleteConfirm`.
- **Proof.** Capture the final Home view, accessibility tree, and disk state. Run `"$CONTROL" screenshot --out transactions/03-home-final.png`, `"$CONTROL" tree --out transactions/03-home-final.tree.txt`, and `"$CONTROL" inspect-ledger --out transactions/03-ledger-final.json`.

## Gotchas

- The universal cent keypad starts at `0.00` and shifts digits left from cents: `4250` enters `42.50`, not `4,250.00`.
- When typing in `tray.field.note`, always dismiss the software keyboard via `keyboard.done` before tapping `expense.save` or lower tray controls.
- Expenses with recorded repayments cannot be deleted (`detail.delete` is disabled with label containing `Undo repayments first`).
- On iOS 26/27 alerts, always scope confirmation taps with `--type XCUIElementTypeButton --id detail.deleteConfirm` so nested alert containers do not intercept the click.
