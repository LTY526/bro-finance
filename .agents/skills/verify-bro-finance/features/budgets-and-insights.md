# Budgets, insights & savings goals

Insights lets a user set overall or per-category monthly spending budgets, drill down from spending categories into subcategories and individual transactions, reserve multi-account savings goal pots, and handle the Overspend Guard when spending exceeds unreserved liquid funds.

## Sub-features

- `budget-create-track` creates a category budget, reflects spending progress (`On track` / `70%+` / `90%+` / `Over`), and respects balance privacy masking.
- `insights-drilldown` drills from a parent category (`Food`) to subcategory (`Food/Dinner`) to Transaction Detail.
- `goal-reserve-overspend` creates a savings goal, tops it up from `Bank`, triggers the **Overspend Guard** when an expense dips into reserved funds, and closes the goal cleanly.

## How to get to it (user POV)

- Select the **Insights** tab (`tab Insights`).
- Tap **Add budget** (`insights.addBudget`) in the **Budgets** section to create a monthly limit, or tap an existing budget card (`insights.budget.<Category|overall>`) to edit/delete it.
- Scroll to **Savings Goals** and tap **Add goal** (`insights.addGoal`) or an existing goal pot (`insights.goal.<Name>`).
- Scroll to **Spending** / **Income** breakdown and tap any category row (`insights.category.<Parent>`) to drill down.

## Driving it with control-bro-finance

Preconditions:

- `"$CONTROL" doctor` reports `"healthy": true` on a clean baseline ledger.

- **Create a $100.00 Food budget.** Switch to **Insights**, open **Add budget**, choose `Food`, and set `$100.00`. Run `"$CONTROL" tab Insights`, `"$CONTROL" tap --id insights.addBudget`, `"$CONTROL" tap --id budget.scope`, `"$CONTROL" tap --label "Food"`, `"$CONTROL" tap --id budget.limit`, `"$CONTROL" digits C10000 --ok`, `"$CONTROL" tap --id budget.save`, and `"$CONTROL" wait --id insights.budget.Food --label-contains '$0.00'`.
- **Log a $75.00 Food/Dinner expense and verify 70%+ alert.** Return to Home and record `$75.00` on `Card` under `Food/Dinner`. Run `"$CONTROL" tab Home`, `"$CONTROL" tap --id home.add`, `"$CONTROL" digits 7500 --ok`, `"$CONTROL" tap --id tray.account.Card`, `"$CONTROL" tap --id tray.category.Food`, `"$CONTROL" tap --id tray.subcategory.Dinner`, `"$CONTROL" tap --id expense.save`, and `"$CONTROL" wait --id home.expense.0`. Return to **Insights** and verify `"$CONTROL" tab Insights`, `"$CONTROL" wait --id insights.budget.Food --label-contains '70%+'`. Capture `"$CONTROL" screenshot --out budgets-and-insights/01-budget-warning.png`.
- **Drill down into Food -> Dinner -> Purchase Detail.** Scroll to `insights.category.Food`, tap it, then tap `insights.subcategory.Food/Dinner`, then `insights.purchase.0`. Run `"$CONTROL" tap --id insights.category.Food --scroll up`, `"$CONTROL" tap --id insights.subcategory.Food/Dinner --scroll up`, `"$CONTROL" tap --id insights.purchase.0`, and `"$CONTROL" wait --id detail.edit`.
- **Fund Bank and create + top up a Savings Goal.** Return to Home, add `$500.00` Income into `Bank`, then create `Japan Trip` (`$300.00` target) in Insights and top up `$200.00` from `Bank`. Run `"$CONTROL" tab Home`, `"$CONTROL" tap --id home.add`, `"$CONTROL" tap --predicate 'type == "XCUIElementTypeButton" AND label == "Income"'`, `"$CONTROL" tap --id tray.field.account`, `"$CONTROL" tap --id tray.account.Bank`, `"$CONTROL" tap --id tray.field.amount`, `"$CONTROL" digits 50000`, `"$CONTROL" tap --id expense.save`. Then: `"$CONTROL" tab Insights`, `"$CONTROL" tap --id insights.addGoal --scroll up`, `"$CONTROL" type --id goal.editor.name --value "Japan Trip"`, `"$CONTROL" tap --id goal.editor.target --scroll up`, `"$CONTROL" digits C30000 --ok`, `"$CONTROL" tap --id goal.editor.save`, `"$CONTROL" tap --id "insights.goal.Japan Trip" --scroll up`, `"$CONTROL" tap --id goal.detail.topUp`, `"$CONTROL" tap --id goal.movement.account.Bank`, `"$CONTROL" digits 20000`, `"$CONTROL" tap --id goal.movement.save`, and `"$CONTROL" wait --id goal.detail.saved --label-equals '$200.00'`.
- **Trigger Overspend Guard on Bank.** Spend `$400.00` from `Bank` (which has `$300.00` unreserved available -> `$100.00` shortfall), auto-fill release, and confirm. Run `"$CONTROL" tab Home`, `"$CONTROL" tap --id home.add`, `"$CONTROL" digits 40000 --ok`, `"$CONTROL" tap --id tray.account.Bank`, `"$CONTROL" tap --id tray.category.Food`, `"$CONTROL" tap --id tray.subcategory.Dinner`, `"$CONTROL" tap --id expense.save`, `"$CONTROL" wait --id overspend.autofill.Bank`. Capture `"$CONTROL" screenshot --out budgets-and-insights/02-overspend-guard.png`, then run `"$CONTROL" tap --id overspend.autofill.Bank`, `"$CONTROL" tap --id overspend.confirm`, and `"$CONTROL" wait --id home.spent --label-equals '$475.00'`.
- **Proof.** Capture final Insights state, accessibility tree, and disk ledger. Run `"$CONTROL" tab Insights`, `"$CONTROL" screenshot --out budgets-and-insights/03-insights-final.png`, `"$CONTROL" tree --out budgets-and-insights/03-insights-final.tree.txt`, and `"$CONTROL" inspect-ledger --out budgets-and-insights/03-ledger.json`.

## Gotchas

- `BudgetEditorSheet` excludes scopes that already have a budget; once all scopes are budgeted, `insights.addBudget` disappears.
- Savings goals can only be topped up from active liquid accounts (`Cash`, `Bank`, `Wallet`, `Savings`) with positive available balance in the goal's currency; attempting to top up from a `$0.00` account fails validation.
- Overspend Guard only appears when an expense or outgoing transfer drops a liquid account below its reserved goal funds; verify Bank has `$500.00` balance and `$200.00` reserved before spending `$400.00`.
- `insights.privacyToggle` controls the same `hideBalances` state as `home.privacyToggle`; remember to toggle it back off if you test masking mid-journey.
