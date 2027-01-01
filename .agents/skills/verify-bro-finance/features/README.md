# bro-finance verification map

This directory is the maintained source for verifying the user-facing behavior of `bro-finance`. Read this index before driving the app, then follow the matching feature file as the recipe.

## Baseline preconditions

- Run `export CONTROL=".agents/skills/verify-bro-finance/scripts/control-bro-finance"`.
- Launch a fresh isolated instance with `"$CONTROL" launch` (uses `BRO_FINANCE_TEST_LEDGER=<run-id>` and `en_US` locale, seeding `USD` base currency with four active accounts: `Bank`, `Wallet`, `Cash`, and `Card`, plus default expense and income categories).
- Run `"$CONTROL" doctor` and require `"healthy": true` with the expected `run_id`, booted simulator `udid`, foreground `local.bro-finance.ios`, isolated `ledger_path`, and matching `git_rev`.
- Never drive a simulator already owned by another verification session or `scripts/check.sh`.

## Driving conventions

- Start every recipe from the clean baseline ledger unless its preconditions specify prior steps.
- Prefer accessibility identifiers (`--id`) over visible text or coordinates.
- Treat every command as literal. Keep quoted labels, identifiers, and flags unchanged.
- Use `"$CONTROL" wait` rather than fixed sleeps after saves, navigation transitions, or relaunches.
- Always run `"$CONTROL" cleanup` after a run (even on failure). Cleanup deletes isolated simulator temp state and stops the spawned Appium server while leaving `.audit/verify-bro-finance/<run-id>/` intact.

## Proof and skip reporting

- Capture both the user action (composer, sheet, or filter state) and the resulting state, not only the final screen.
- UI proof includes a PNG screenshot (`screenshot --out ...`) and an accessibility tree snapshot (`tree --out ...`) with the app state clearly visible.
- Mutation proof includes a read-only side-effect check (`inspect-ledger --out ...`) confirming the persisted JSON record and `audit-log.jsonl` entry, plus a `relaunch` check when verifying durability.
- Record the feature ID and entry point used alongside every artifact path.
- If a feature path cannot be reached because a precondition is missing, report the failure with the attempted command and unmet precondition and document it under that feature's `Gotchas`. Never weaken a journey to make it pass.
- Do not report a skipped entry point as verified through a different path.

## Feature entry contract

Each feature file starts with an H1 title and one paragraph describing the user-visible behavior. It then uses exactly four H2 sections in this order.

1. `Sub-features` lists short IDs with one line for each behavior.
2. `How to get to it (user POV)` lists every user entry point.
3. `Driving it with control-bro-finance` starts with `Preconditions:` and uses labeled bullets that pair each user action with an exact command and observable result.
4. `Gotchas` lists traps that can waste or invalidate a verification run.

Keep implementation details out of the map. Name only user paths, stable handles, required state, commands, and observable proof.

## Features

- [Transactions](./transactions.md) covers recording Expense, Income, and Transfer entries with the cent keypad, editing, deleting, and cold-relaunch persistence.
- [Bill splitting & repayments](./bill-splitting.md) covers equal and custom friend splits, partial and full repayments, settling/reopening shares, and undoing repayments.
- [Accounts & balance history](./accounts.md) covers adding accounts, archiving, Net Worth summary totals, and Net Worth / per-account Balance History charts.
- [Budgets, insights & savings goals](./budgets-and-insights.md) covers monthly budgets, category drill-down, savings goal pots, and the Overspend Guard.
- [Search, calendar & privacy](./search-and-privacy.md) covers global transaction search with filters and tags, Calendar month view, Hide balances masking, and Clear transactions with safety snapshot recovery.
