# Bill splitting & repayments

Bill splitting lets a user split an expense equally or by custom amounts among friends, collect full or partial repayments into any account, settle or reopen a friend's remaining share, and undo recorded repayments with full balance reversal.

## Sub-features

- `split-equal` splits an expense evenly across you and added friends and updates Home's **Owed to you** queue.
- `split-custom` switches to custom shares and validates that friend shares do not exceed the bill total.
- `repay-partial-settle` records a partial repayment with **Settle remaining**, then reopens the share from Transaction Detail.
- `repay-undo` undoes a recorded repayment from Transaction Detail, restoring the owed amount and reversing the receiving account credit.

## How to get to it (user POV)

- Inside **Add transaction** or **Edit transaction** (for an Expense), tap **Split** (`expense.split`).
- On **Home**, tap any pending share row under **Owed to you · All months** (`home.repay.0`) to record a repayment.
- Open the split expense to **Transaction Detail** and use inline **+ Repay** (`detail.repay.<index>`), **Reopen** (`detail.reopen.<index>`), friend actions (`detail.friendActions.<index>`), or repayment **Undo** (`detail.undo.<index>`).

## Driving it with control-bro-finance

Preconditions:

- `"$CONTROL" doctor` reports `"healthy": true` on a clean baseline ledger (`home.spent` is `$0.00`).

- **Create a $90.00 expense on Card.** Open the composer, choose `Card`, enter `$90.00`, and note `Dinner`. Run `"$CONTROL" tap --id home.add`, `"$CONTROL" tap --id tray.field.account`, `"$CONTROL" tap --id tray.account.Card`, `"$CONTROL" tap --id tray.field.amount`, `"$CONTROL" digits 9000`, `"$CONTROL" type --id tray.field.note --value "Dinner"`, and `"$CONTROL" tap --id keyboard.done`.
- **Add equal split for two friends.** Open the split sheet and add `Alice` and `Bob`. Run `"$CONTROL" tap --id expense.split`, `"$CONTROL" type --id split.name --value "Alice"`, `"$CONTROL" tap --id split.add`, `"$CONTROL" type --id split.name --value "Bob"`, `"$CONTROL" tap --id split.add`. Verify `"$CONTROL" wait --contains "You + 2 friends"`, capture `"$CONTROL" screenshot --out bill-splitting/01-split-sheet.png`, then save with `"$CONTROL" tap --id split.done` and `"$CONTROL" tap --id expense.save`.
- **Verify Home totals and owed queue.** Run `"$CONTROL" wait --id home.spent --label-equals '$90.00'` and `"$CONTROL" wait --id home.owed --label-equals '$60.00'`. Card carries the full `$90.00` charge and `$60.00` appears under **Owed to you**.
- **Record a partial $20.00 repayment with Settle remaining.** Tap the first owed row, enter `$20.00`, toggle `repayment.settleRemaining` on, and save into `Bank`. Run `"$CONTROL" tap --id home.repay.0`, `"$CONTROL" wait --id repayment.amount`, `"$CONTROL" digits C2000`, `"$CONTROL" tap --id repayment.settleRemaining`, capture `"$CONTROL" screenshot --out bill-splitting/02-partial-repayment.png`, and run `"$CONTROL" tap --id repayment.save`. Verify `"$CONTROL" wait --id home.spent --label-equals '$70.00'`, `"$CONTROL" wait --id home.owed --label-equals '$30.00'`, and `"$CONTROL" wait --id home.repayment.0`.
- **Reopen settled share and undo repayment in Detail.** Open the expense and confirm `Settled` appears. Run `"$CONTROL" tap --id home.expense.0 --scroll up`, `"$CONTROL" wait --label "Settled"`, then reopen via `"$CONTROL" tap --id detail.reopen.0` and `"$CONTROL" wait --label '$10.00 remaining'`. Confirm `detail.delete` is disabled while a repayment exists by checking `"$CONTROL" text --id detail.delete --scroll up` (`"enabled": false`), then scroll back and undo: `"$CONTROL" tap --id detail.undo.0 --scroll down` and `"$CONTROL" tap --type XCUIElementTypeButton --id detail.undoConfirm`.
- **Confirm balances reversed.** Return to Home and Accounts. Run `"$CONTROL" tab Home`, `"$CONTROL" wait --id home.spent --label-equals '$90.00'`, `"$CONTROL" wait --id home.owed --label-equals '$60.00'`, `"$CONTROL" tab Accounts`, and `"$CONTROL" wait --id accounts.Bank --label-contains '$0.00'`.
- **Proof.** Capture final evidence and disk ledger state. Run `"$CONTROL" screenshot --out bill-splitting/03-accounts-reversed.png`, `"$CONTROL" tree --out bill-splitting/03-accounts-reversed.tree.txt`, and `"$CONTROL" inspect-ledger --out bill-splitting/03-ledger.json`.

## Gotchas

- Always clear the prefilled remaining balance (`C` via `"$CONTROL" digits C2000`) in `RepaymentSheet` before typing a partial amount; otherwise new digits append to the prefilled amount.
- When `split.name` has non-empty unsaved text, `split.done` stays disabled until you tap `split.add` or clear the field.
- While repayments exist on an expense, its total amount cannot be edited (`tray.field.amount` is disabled) and `detail.delete` is disabled until all repayments are undone.
- On `Home`, when `Owed to you` has more than 3 shares, shares beyond index 2 require tapping `home.moreShares` first.
