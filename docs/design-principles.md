# Design principles

Last reviewed: 2026-12-31

## Conflict priority

When two principles pull in opposite directions, resolve in this order:
1. Data safety and historical truth (`DP-01`, `DP-02`)
2. Sideload-ready local-first ownership and zero-leak privacy (`DP-03`)
3. Zero-friction everyday entry and editing (`DP-04`)
4. Native Apple foundation and shared compact primitives (`DP-05`)

If two principles in the same tier conflict, or a proposed change requires breaking a principle outside its escape hatch, stop and escalate to the user as an explicit decision.

## Principles

### DP-01. Protect live ledger data over persistence simplicity
- **Tradeoff:** Prefer fail-closed safety snapshots, atomic writes, and clean backward-compatible schema reads over minimal persistence code or breaking schema resets.
- **Why:** `bro-finance` holds years of real personal financial history on-device with no cloud server to recover from. Extra migration and backup safety code is far cheaper than corrupting or locking out a live ledger.
- **Except when:** The data is strictly ephemeral UI/debug state (such as `StyleDebugStore` preferences or isolated test ledgers under `BRO_FINANCE_TEST_LEDGER`) carrying no user financial history, or the user explicitly approves a one-time breaking format change with a verified export/re-import path.
- **Anti-example:** Dropping v1/v2/v3 decode support just to simplify `LocalPurchaseStore`, or allowing `Restore Backup`, `Clear Transactions`, or `Reset All Data` to proceed when writing the pre-destructive safety snapshot fails.
- **Status:** active

### DP-02. Preserve user-entered and bank-settled truth over automated recalculation
- **Tradeoff:** Prefer preserving exact user-entered figures, manual overrides, and dated adjustments over silently overwriting values from market feeds or retroactively mutating historical records.
- **Why:** Banks and card issuers set actual FX rates, fees, and loan balances—not theoretical market averages or amortization formulas. Rewriting history or clobbering manual overrides breaks trust in past reports and balance charts.
- **Except when:** The user explicitly triggers a reset/unpin action (such as resetting a pinned currency in Currency Settings) or selects a view-time reporting mode (such as viewing past reports at `Current rate` without mutating stored transactions).
- **Anti-example:** Letting Frankfurter FX sync overwrite a user-pinned currency rate, ignoring a transaction's saved `originalTotal` when it already matches the reporting currency, or mutating `Account.openingBalance` retroactively during `syncLoanBalance` instead of appending a dated `BalanceAdjustment`.
- **Status:** active

### DP-03. Keep core flows local, sideload-ready, and zero-leak by default over cloud or OS convenience
- **Tradeoff:** Prefer offline, zero-entitlement local execution and strict opt-in for any network call or data exposure over cloud sync, paid Apple Developer entitlements, or looser OS integrations.
- **Why:** `bro-finance` is a single-user personal ledger distributed via free-cert sideload, where paid entitlements (CloudKit, iCloud containers, push) break builds and unasked-for external traffic or data leaks violate the app's private-by-design intent.
- **Except when:** An optional feature uses a free, keyless, zero-personal-data endpoint (like Frankfurter FX) that defaults to `Off`, exposes local files only behind an explicit user toggle (such as Files auto-backup mirroring), or the user explicitly decides to adopt a paid Apple Developer account for a specific capability.
- **Anti-example:** Enabling automated FX sync by default on fresh installs, requiring CloudKit/iCloud Drive entitlements for backups, or letting `GetAccountBalanceIntent` return a numeric `ReturnsValue<Double>` while Face ID lock or `Hide balances` is enabled.
- **Status:** active

### DP-04. Keep everyday entry and editing frictionless over accounting guardrails
- **Tradeoff:** Prefer immediate, unrestricted transaction entry and editing over statement reconciliation locks, period-freeze warnings, or mandatory reassignment prompts.
- **Why:** A personal ledger only stays accurate if logging and correcting everyday entries feels effortless; heavy accounting ceremony adds friction on normal accounts without solving a real problem for a single user.
- **Except when:** An action would break a hard domain invariant that makes displayed balances untruthful (such as spending below a Savings Goal's reserved balance, guarded by `OverspendPotReleaseSheet`), involves a bulk destructive action (`Restore Backup`, `Clear Transactions`, `Reset All Data`), or represents a scheduled transaction whose amount/FX may vary (`Due Queue` confirm-before-post default).
- **Anti-example:** Adding statement reconciliation checkpoints, "Out of sync" badges, or edit/delete confirmation warnings to normal Bank/Wallet/Cash accounts, or forcing users to reassign historical transactions before deleting a category instead of keeping the label by default.
- **Status:** active

### DP-05. Build on native Apple frameworks and shared compact primitives over external dependencies or one-off UI
- **Tradeoff:** Prefer Apple's native iOS 26 frameworks and design language—backed by reusable shared compact primitives where stock controls are too bulky—over adding third-party runtime dependencies or inventing screen-specific UI forks.
- **Why:** System frameworks (`SwiftUI`, `Swift Charts`, `zlib`, `SQLite3`, `CryptoKit`, `VisionKit`) keep sideloaded builds lean and resilient, while centralizing compact controls (`TransactionInputTray`, `EditorialComponents`, `SweetUI`, and future shared Bro Apps components) preserves density and visual consistency across apps.
- **Except when:** Native Apple APIs lack a required capability entirely (justifying a vetted minimal dependency), or stock iOS controls are too oversized or rigid for a high-frequency financial screen (justifying a reusable shared primitive rather than a one-off view).
- **Anti-example:** Adding a third-party SPM library for ZIP or SQLite when system `zlib`/`SQLite3` already covers the need, building a bespoke numeric keypad or ad-hoc `Form` sheet for one feature instead of reusing `CalculatorAmountPicker` / `TransactionInputTray` and shared editorial components, or enabling `.tabBarMinimizeBehavior(.onScrollDown)` on a `TabView` hosting a bottom-right floating `+` FAB (iOS 26 exposes no public collapse animation progress, causing hardware `hitTest` lag and desync).
- **Status:** active
