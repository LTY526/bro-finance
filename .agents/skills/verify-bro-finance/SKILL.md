---
name: verify-bro-finance
description: "Drive and verify the real bro-finance native iOS SwiftUI app on iOS Simulator via Appium XCUITest, inspect isolated on-disk ledger and audit-log persistence, and capture proof artifacts. Reach for this skill whenever you need end-to-end UI or behavioral proof of bro-finance features, bug fixes, or regressions."
---

# Verify bro-finance

Drives the real `bro-finance` iOS app (`local.bro-finance.ios`) on an iOS 26+ iPhone Simulator using `.agents/skills/verify-bro-finance/scripts/control-bro-finance` (Python 3 stdlib + Appium XCUITest + `xcrun simctl`).

- **Primary surface:** Native iOS 26+ SwiftUI app (`bro-finance.xcodeproj`, scheme `bro-finance`, bundle ID `local.bro-finance.ios`) with 4 tabs (`Home`, `Insights`, `Accounts`, `Settings`).
- **Secondary surfaces:**
  - Automated unit + sequential XCUITest runner: `./scripts/check.sh` (`--static-only`, `-only-testing:BroFinanceTests`, or full suite).
  - Offline Realbyte Money Manager `.mmbak` SQLite converter CLI: `python3 scripts/convert_mmbak.py <path-to-backup.mmbak>`.
- **Feature map:** Read [`features/README.md`](features/README.md) before driving a feature. It indexes all mapped user journeys and proof rules.

## Launch

Build the simulator app (incremental, skipped with `--skip-build`), boot an available iOS 26+ iPhone simulator (prefers `iPhone 18 Pro`), install `bro-finance.app`, start an isolated Appium XCUITest server on ephemeral localhost ports, and launch `local.bro-finance.ios` with:

- `BRO_FINANCE_TEST_LEDGER=<run-id>`: isolates the ledger (`<container>/tmp/<run-id>.json`), append-only audit log (`<run-id>-audit-log.jsonl`), auto-backups (`<run-id>-AutoBackups`), receipts (`bro-finance-test-receipts-<run-id>`), and in-memory UserDefaults for Appearance, Privacy, Auto Backups, and FX Sync (leaving `fxAutoSync = Off` so zero outbound network requests occur).
- `-AppleLanguages (en) -AppleLocale en_US`: pins English labels and `USD` (`$0.00`) formatting.
- Fresh empty ledger seeding: `LedgerSession.freshLedger(currency: "USD")` automatically creates the four default accounts (`Bank`, `Wallet`, `Cash`, `Card`) and default expense/income category groups on first launch.

```bash
export CONTROL=".agents/skills/verify-bro-finance/scripts/control-bro-finance"
"$CONTROL" launch
```

Optional flags:

- `--run-id <id>`: set an explicit isolated run ID (otherwise auto-generated as `verify-YYYYMMDD-HHMMSS-<hex>`).
- `--udid <SIMULATOR_UDID>`: pin a specific iOS 26+ iPhone simulator (required to run two verification sessions concurrently).
- `--seed-ledger <path.json>`: copy a pre-built ledger JSON into `<container>/tmp/<run-id>.json` before app startup.
- `--evidence-dir <dir>`: override the proof output directory (defaults to `.audit/verify-bro-finance/<run-id>/`, which is gitignored).
- `--skip-build`: reuse `.build/xcode/Build/Products/Debug-iphonesimulator/bro-finance.app` without re-running `xcodebuild build`.

**Readiness:** `launch` does not return when the process spawns — it waits until `home.spent` is present in the live accessibility tree and prints a JSON summary containing `run_id`, `udid`, `appium_port`, `wda_port`, `appium_pid`, `ledger_path`, `audit_log_path`, and `evidence_dir`.

**Isolation:** Each simulator UDID is guarded by `/tmp/bro-finance-verify-sim-<udid>.lock`, and `launch` also respects `/tmp/bro-finance-sim.lock` (used by `scripts/check.sh`). `launch` refuses to double-drive an already-claimed simulator rather than corrupting another session. To run two instances side by side, pass distinct `--udid` values (e.g. `iPhone 18 Pro` and `iPhone 18 Pro Max` from `xcrun simctl list devices available`).

**Teardown:** Always run `"$CONTROL" cleanup` when finished or after any failed attempt (see [Cleanup](#cleanup)).

## Doctor

Run this read-only check before driving a feature and whenever anything looks off:

```bash
"$CONTROL" doctor
```

Exits `0` with a JSON health report only when ALL of these pass:

1. The Appium server PID started by this run is alive and `/status` reports `ready: true`.
2. The target simulator UDID is `Booted`.
3. The active WebDriver session confirms foreground `bundleId == "local.bro-finance.ios"`.
4. The isolated test ledger file (`<container>/tmp/<run-id>.json`) exists on disk (confirming we are not touching the user's real `Application Support/ledger.json`).
5. `git rev-parse --short HEAD` and `project.yml` (`MARKETING_VERSION` / `CURRENT_PROJECT_VERSION`) still match the build launched by this run.

## Drive

Always prefer stable accessibility identifiers (`--id`) over labels or coordinates. `bro-finance` exposes explicit identifiers across all tabs and sheets:

```bash
# Switch tabs
"$CONTROL" tab Home
"$CONTROL" tab Insights
"$CONTROL" tab Accounts
"$CONTROL" tab Settings

# Open Add Transaction composer, enter $42.50 on Wallet -> Food/Dinner, add a note, and save
"$CONTROL" tap --id home.add
"$CONTROL" digits 4250 --ok
"$CONTROL" tap --id tray.account.Wallet
"$CONTROL" tap --id tray.category.Food
"$CONTROL" tap --id tray.subcategory.Dinner
"$CONTROL" type --id tray.field.note --value "Coffee run"
"$CONTROL" tap --id keyboard.done
"$CONTROL" tap --id expense.save

# Assert live UI state
"$CONTROL" wait --id home.spent --label-equals '$42.50'
"$CONTROL" text --id home.expense.0

# Verify persistence across cold app restart (same isolated BRO_FINANCE_TEST_LEDGER)
"$CONTROL" relaunch
"$CONTROL" wait --id home.spent --label-equals '$42.50'

# Scroll to off-screen rows, swipe rows for swipe actions, or tap segmented/alert buttons
"$CONTROL" tap --id detail.delete --scroll up
"$CONTROL" tap --type XCUIElementTypeButton --id detail.deleteConfirm
"$CONTROL" swipe --direction left --id accounts.Portfolio
"$CONTROL" tap --predicate 'type == "XCUIElementTypeButton" AND label == "Calendar"'
```

Secondary surfaces:

- **Offline `.mmbak` CLI:** run `python3 scripts/convert_mmbak.py <file.mmbak> --output <out.json>` and verify stdout, stderr, exit code `0`, and output JSON parity.
- **Test suite:** run `./scripts/check.sh --static-only` for static invariants + SwiftLint, or `./scripts/check.sh -only-testing:BroFinanceTests` / `./scripts/check.sh` for unit and XCUITest coverage (never run simultaneously with an active `control-bro-finance` session on the same simulator).

## Evidence

Proof artifacts default to `.audit/verify-bro-finance/<run-id>/` (relative `--out` paths passed to `screenshot`, `tree`, and `inspect-ledger` resolve inside `evidence_dir`). Because `.audit/` is gitignored, proof files never dirty `git status` and survive `cleanup`.

Capture evidence at every meaningful transition:

```bash
# Visual screenshot (PNG via xcrun simctl io)
"$CONTROL" screenshot --out transactions/01-composer.png

# Accessibility tree snapshot (compact text; add --xml for raw XCUIElement XML)
"$CONTROL" tree --out transactions/02-home.tree.txt

# On-disk ledger + audit-log verification (side-effect proof)
"$CONTROL" inspect-ledger --out transactions/03-ledger.json
```

**Proof standards:**

- Exercise the real user path through UI taps, keypad input, and text entry — never mutate `ledger.json` directly to fake an action.
- Capture both the action/composer state and the resulting state, not only the final screen.
- Pair visible UI proof (PNG screenshot + accessibility tree snapshot) with on-disk side-effect proof (`inspect-ledger` showing the persisted purchase/account/budget/goal and corresponding `audit-log.jsonl` entry).
- For persistence claims, run `"$CONTROL" relaunch` and re-read both UI state and `inspect-ledger`.
- **Network safety:** `FXSyncSettings` defaults to `Off` under `BRO_FINANCE_TEST_LEDGER`, so no outbound network traffic occurs during normal runs. Only trigger `settings.fxUpdateNow` when intentionally verifying live Frankfurter FX sync.
- **Destructive actions:** `settings.clearTransactions` writes a mandatory `Before clear` safety snapshot to `<container>/tmp/<run-id>-AutoBackups`; verify that side effect in `Settings -> Auto Backups` when proving destructive flows.

## Cleanup

Always tear down the session you launched — including after failed runs — so simulators, locks, and Appium processes are never stranded:

```bash
"$CONTROL" cleanup
```

What `cleanup` does:

1. Closes the WebDriver session (`DELETE /session/<id>`).
2. Terminates `local.bro-finance.ios` on the target simulator.
3. Stops **only** the Appium server process group PID recorded in `/tmp/bro-finance-verify/<run-id>/state.json` (never kills by process name).
4. Deletes **only** the isolated `<run-id>*` temp files inside the simulator's app data container (`tmp/<run-id>.json`, `tmp/<run-id>-audit-log.jsonl`, `tmp/<run-id>-AutoBackups`, `tmp/<run-id>-FilesAutoBackups`, `tmp/bro-finance-test-receipts-<run-id>`).
5. Shuts down the simulator only if this run booted it (pass `--keep-simulator` to leave it booted).
6. Removes `/tmp/bro-finance-verify/<run-id>/` and releases `/tmp/bro-finance-verify-sim-<udid>.lock`.
7. **Preserves `evidence_dir` (`.audit/verify-bro-finance/<run-id>/`)** and prints `surviving_evidence_files` so you can confirm the proof is intact.

## Helpers

`.agents/skills/verify-bro-finance/scripts/control-bro-finance` (executable, Python 3 stdlib only, auto-discovers `appium` on `PATH` or `~/.nvm` / Homebrew):

| Subcommand | Example invocation | Purpose |
| --- | --- | --- |
| `launch` | `"$CONTROL" launch [--run-id ID] [--udid UDID] [--skip-build] [--seed-ledger FILE] [--evidence-dir DIR]` | Build, boot, install, start isolated Appium session, wait for `home.spent` |
| `doctor` | `"$CONTROL" doctor [--run-id ID]` | Read-only health, isolation, and revision check |
| `tab` | `"$CONTROL" tab Home\|Insights\|Accounts\|Settings` | Switch bottom tab |
| `tap` | `"$CONTROL" tap --id <id> [--scroll up\|down] [--double] [--index N]` | Tap element by `--id`, `--label`, `--contains`, `--type`, or `--predicate` |
| `type` | `"$CONTROL" type --id <id> --value "Dinner" [--clear]` | Focus field, optionally clear, and type text |
| `digits` | `"$CONTROL" digits 10000 [--ok]` | Tap `calc.key.*` buttons (`0-9`, `.`, `+`, `-`, `=`, `C`) on the cent keypad |
| `swipe` | `"$CONTROL" swipe --direction up\|down\|left\|right [--id <id>] [--count N]` | Swipe viewport or a specific list row |
| `text` | `"$CONTROL" text --id <id> [--scroll up\|down]` | Read element `label`, `value`, `enabled`, `selected`, `visible`, `rect` |
| `wait` | `"$CONTROL" wait --id <id> [--gone \| --label-equals STR \| --label-contains STR]` | Wait for UI condition without fixed sleeps |
| `tree` | `"$CONTROL" tree [--xml] [--out rel/path.tree.txt]` | Capture accessibility hierarchy snapshot |
| `screenshot` | `"$CONTROL" screenshot --out rel/path.png` | Capture Simulator PNG via `xcrun simctl io` |
| `inspect-ledger` | `"$CONTROL" inspect-ledger [--raw] [--out rel/path.json]` | Inspect isolated on-disk `ledger.json` and `audit-log.jsonl` |
| `relaunch` | `"$CONTROL" relaunch` | Cold-restart app with the same isolated `BRO_FINANCE_TEST_LEDGER` |
| `cleanup` | `"$CONTROL" cleanup [--run-id ID] [--keep-simulator]` | Tear down session, Appium PID, and temp files; preserve `evidence_dir` |
