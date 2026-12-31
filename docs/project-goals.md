# Project goals

Last reviewed: 2026-12-31

## Project goals

### PG-01. Fast, frictionless daily logging on iPhone
- **Outcome:** Recording everyday expenses, income, transfers, splits, and repayments stays fast, predictable, and visually clean across Dark and Light modes on iOS 26+ iPhones, even on multi-year ledgers.
- **Measured by:**
  1. `./scripts/check.sh -only-testing:BroFinanceUITests` (Debug & Release sequential UI flows on `iPhone 18 Pro`)
  2. Dark & Light Release visual audit on `iPhone 18 Pro` / physical iPhone for new or modified screens
  3. Named human/device check on a real multi-year ledger (5-year `.mmbak`-scale history): cold launch, Home scroll, Search, and Balance History scrub with no perceptible hitching
- **Current baseline:** `35/35 BroFinanceUITests` passing in Debug & Release (`2026-12-31`, PR `#19` at `5c2bb18`), plus targeted UI smoke (`1/1`) & Dark/Light `@3x` visual audit clean (`0.00pt` minimized `48x48pt` FAB symmetry at `bro-design v0.1.5`, `2026-12-31`, PR `#21` at `e1f7f4c`) and `testBackupSectionAndVersionFooter` passing on `v0.6.3` (`327b4ea`); multi-year ledger responsiveness check `unmeasured`
- **Target:** `100% BroFinanceUITests` pass in Debug & Release, zero clipped/overlapping controls in Dark & Light audits, and smooth interactive responsiveness recorded on a real multi-year ledger.
- **Status:** active

### PG-02. Cent-exact, auditable ledger truth
- **Outcome:** Every account balance, Net Worth/Available/Debt total, split `netCost`, Savings Goal reserve, loan accrual/sync, investment valuation, and historical FX report stays cent-exact (`Int128`/`Decimal`), invariant-safe, and traceable through the local audit log.
- **Measured by:** `./scripts/check.sh -only-testing:BroFinanceTests` (Debug & Release across `DomainTests`, `ApplicationTests`, `InfrastructureTests`, and `AppTests`)
- **Current baseline:** `299/299 BroFinanceTests` passing across 14 suites in Debug & Release (`2026-12-31`, PR `#21` at `e1f7f4c`)
- **Target:** `100% BroFinanceTests` pass in Debug & Release with every new accounting rule or mutation command covered by deterministic invariant tests and zero cent drift.
- **Status:** active

### PG-03. Zero-loss sideload durability and recovery
- **Outcome:** Unsigned `arm64` Release builds install cleanly via sideload, upgrade live ledgers across schema versions without data loss, and recover cleanly from `.zip`, `.json`, `.mmbak`, and automatic local safety snapshots.
- **Measured by:**
  1. `./scripts/check.sh -configuration Release ENABLE_TESTABILITY=YES ONLY_ACTIVE_ARCH=YES` (full Release unit + UI suite) + pure Release `iphoneos` build without `ENABLE_TESTABILITY`
  2. Unsigned Release `arm64` IPA packaging & manifest check (`MinimumOSVersion = 26.0`, `UIFileSharingEnabled = true`, zero paid-only entitlements)
  3. Named human/device check: pre-release upgrade & restore smoke test on a copy of a live ledger
- **Current baseline:** `299/299` Release unit (`e1f7f4c`) + `35/35` Release UI (`5c2bb18`) tests passing, `0` `bro-design` drift violations across `67` Swift files, and `bro-finance-0.6.3-unsigned.ipa` verified (`5.24 MB`, `arm64`, build `19`, `MinimumOSVersion = 26.0`, `UIFileSharingEnabled = true`, zero paid entitlements, `2026-12-31`, `v0.6.3` at `327b4ea`); formal live-ledger upgrade smoke check `unmeasured`
- **Target:** Every release produces a verified unsigned `arm64` IPA with `100%` Release test pass and a verified zero-loss upgrade/restore check on live-scale data.
- **Status:** active

## Subsystem goals

### Subsystem: ledger-engine
Covers `src/Domain` and `src/Application` (`Ledger`, `Purchase`, `LoanCalculator`, `SavingsGoal`, `InvestmentValuation`, `ExchangeRateSnapshot`, `LedgerSession`, and reporting queries).

#### SG-ledger-engine-01. Exact balances, splits, loans, and goal reserve invariants
- **Outcome:** Cash-flow balances (`Int128`), split `netCost`/`repaymentSurplus`, Savings Goal reserves (`reserved <= max(0, balance)`), loan daily/monthly-rest accrual & dated `BalanceAdjustment` sync, and investment valuations stay mathematically consistent across all edits and deletes.
- **Measured by:** `./scripts/check.sh -only-testing:BroFinanceTests` (covering `tests/DomainTests/*` and `tests/ApplicationTests/*`, including suites `V4AccountLoanCategoryTests`, `V4LoanAutoInterestTests`, `V4AccountLoanCategorySessionTests`, `V4LoanAutoInterestSessionTests`, and `LoanBalanceAdjustmentTests`)
- **Current baseline:** Passing within `299/299 BroFinanceTests` in Debug & Release (`2026-12-31`, PR `#21` at `e1f7f4c`; subsystem-only count not tracked separately)
- **Target:** Every new domain rule or command ships with boundary tests (zero, negative, backdated, same-day, cross-currency, and undo/delete paths) passing in Debug & Release.
- **Non-regression bar:** `0` failing Domain/Application tests; `Ledger.validate()` always rejects unbacked Savings Goal reserves; `syncLoanBalance` never mutates `Account.openingBalance` retroactively; `Domain` remains free of `SwiftUI`/`UIKit` dependencies.
- **Status:** active

#### SG-ledger-engine-02. Historical FX immutability and manual override fidelity
- **Outcome:** Past reports in `.transactionDate` mode stay immutable when later market rates change, honor saved `originalTotal` whenever `originalCurrency == target`, and never overwrite user-pinned currency overrides during automated FX sync.
- **Measured by:** `./scripts/check.sh -only-testing:BroFinanceTests/HistoricalFXTests -only-testing:BroFinanceTests/FXRateSyncServiceTests -only-testing:BroFinanceTests/FXSyncSettingsTests`
- **Current baseline:** Passing within `299/299 BroFinanceTests` in Debug & Release (`2026-12-31`, PR `#21` at `e1f7f4c`)
- **Target:** `100%` pass across dated lookup, proportional `Decimal` split scaling on `originalTotal`, pinned-override preservation, off-by-default sync, and deterministic `Ledger` encoding.
- **Non-regression bar:** Auto-FX sync defaults to `Off` (zero outbound requests on fresh install); sync never mutates pinned currencies; live account balances and Net Worth always convert at current rates while `.transactionDate` historical reports remain stable.
- **Status:** active

### Subsystem: persistence-backup
Covers `src/Infrastructure` and receipt storage (`LocalPurchaseStore`, `LedgerBackup`, `ZipArchive`, `AutoBackupStore`, `AuditLogStore`, `MoneyManagerImporter`, `ReceiptFileStore`).

#### SG-persistence-backup-01. Fail-closed migrations, atomic writes, and safety snapshots
- **Outcome:** Schema upgrades, restores, clears, and resets never corrupt `ledger.json`, always capture a recovery snapshot before mutating live data, and maintain a process-safe append-only `audit-log.jsonl`.
- **Measured by:** `./scripts/check.sh -only-testing:BroFinanceTests` (covering `LocalPurchaseStoreTests.swift`, `AutoBackupStoreTests`, and `AuditLogStoreTests`; fast subset: `./scripts/check.sh -only-testing:BroFinanceTests/AutoBackupStoreTests -only-testing:BroFinanceTests/AuditLogStoreTests`)
- **Current baseline:** Passing within `299/299 BroFinanceTests` in Debug & Release (`2026-12-31`, PR `#21` at `e1f7f4c`)
- **Target:** `100%` pass across v1–v3 loading/migration, permanent pre-migration copy (`ledger.pre-v3.json`), deterministic SHA-256 backup deduplication, fail-closed pre-destructive safety snapshots, and locked audit log rotation.
- **Non-regression bar:** Destructive actions (`Restore Backup`, `Clear Transactions`, `Reset All Data`) must abort if writing the pre-destructive safety snapshot fails; `LocalPurchaseStore` keeps clean reads for supported prior schemas (`1...3`); unavailable protected data never silently truncates `ledger.json` or `audit-log.jsonl`.
- **Status:** active

#### SG-persistence-backup-02. Lossless ZIP, JSON, and Money Manager (.mmbak) portability
- **Outcome:** Exported `.zip` archives round-trip `ledger.json`, `audit-log.jsonl`, and all referenced `Receipts/YYYY/MM/...` files atomically with ZIP security guards, and `.mmbak` imports preserve cent-exact parity across every account.
- **Measured by:** `./scripts/check.sh -only-testing:BroFinanceTests` (covering `LedgerBackupTests.swift`, `LedgerBackupV2Tests.swift`, `MoneyManagerImporterTests`, and `ReceiptFileStoreTests.swift`; fast importer subset: `./scripts/check.sh -only-testing:BroFinanceTests/MoneyManagerImporterTests`)
- **Current baseline:** Passing within `299/299 BroFinanceTests` in Debug & Release (`2026-12-31`, PR `#21` at `e1f7f4c`); real 5-year `.mmbak` backup verified `45/45` accounts to exact cent (`2026-12-17`, `.masterplan/v4/decisions.md` `V4-L08`)
- **Target:** `100%` pass on atomic round-trip restore, rollback-on-failure, security rejection, and `.mmbak` parity using zero third-party runtime dependencies (`zlib`, `SQLite3`, `CryptoKit`).
- **Non-regression bar:** Failed restore leaves existing live ledger, receipts, and audit log untouched; Zip Slip paths, symlinks, duplicate entries, and archives exceeding `512 MB` or `5,000` entries are always rejected; `.mmbak` import fails closed if any account misses cent-exact parity.
- **Status:** active

### Subsystem: entry-and-privacy-ui
Covers `src/App` daily capture, navigation, Shortcuts, theming, and privacy controls (`ExpenseView`, `TransactionInputTray`, `SplitBillSheet`, `RepaymentSheet`, `PurchaseDetailView`, `BroFinanceIntents`, `PrivacyLock`, `AppearanceStore`).

#### SG-entry-and-privacy-ui-01. Predictable capture flows and Dark/Light UI integrity
- **Outcome:** Transaction, split, repayment, schedule, goal, and account entry flows stay fast and predictable, and Dark/Light layouts remain legible and untruncated across all 6 theme presets.
- **Measured by:**
  1. `./scripts/check.sh -only-testing:BroFinanceTests` (covering `CalculatorEngineTests.swift`, `SplitDraftTests`, `EditorialFormattingTests.swift`, `CategoryCatalogTests.swift`, `AppearanceStoreTests.swift`, `BroTabBarCollapseTests.swift`)
  2. `./scripts/check.sh -only-testing:BroFinanceUITests` (Debug & Release on `iPhone 18 Pro`)
  3. Named human/device check: Dark & Light visual audit of modified screens + multi-year ledger scroll/search/scrub responsiveness check
- **Current baseline:** `35/35 BroFinanceUITests` (`5c2bb18`), `299/299 BroFinanceTests` (`e1f7f4c`), Dark/Light `@3x` visual audit clean (`0` `bro-design` drift violations across `67` Swift files, `0.00pt` minimized FAB symmetry, `2026-12-31`, PR `#21`), and `testBackupSectionAndVersionFooter` passing on `v0.6.3` (`327b4ea`); multi-year ledger responsiveness check `unmeasured`
- **Target:** `100%` unit + sequential UI test pass in Debug & Release, zero truncated labels/pills in Dark & Light audits, and recorded smooth responsiveness on a multi-year ledger.
- **Non-regression bar:** ATM `0.00` cent-shift keypad (`CalculatorEngine`) and `ExpenseView` auto-stepping (`Amount -> Note -> Account -> Category`) never regress; normal accounts remain free of reconciliation lock/warning friction; `BRO_FINANCE_TEST_LEDGER` stays isolated from live ledger and user preferences.
- **Status:** active

#### SG-entry-and-privacy-ui-02. Zero-leak privacy across views, Shortcuts, reminders, and logs
- **Outcome:** Enabling Face ID / Passcode lock or `Hide balances` prevents numeric amounts from leaking through UI views, charts, Apple Shortcuts return values/dialogs, local reminders, or audit-log summaries.
- **Measured by:** `./scripts/check.sh -only-testing:BroFinanceTests` (covering `PrivacyLockTests.swift`, `BroFinanceIntentsTests.swift`, `ShortcutsDomainTests.swift`, `ShortcutsSessionTests.swift`) + `BroFinanceUITests` privacy/audit-log assertions
- **Current baseline:** Passing within `299/299` unit (`e1f7f4c`) + `35/35` UI (`5c2bb18`) tests in Debug & Release (`2026-12-31`, PR `#19` / `#21`)
- **Target:** `100%` pass across lock/masking, Shortcuts redaction, and `Ask Each Time` account-prompt tests whenever a new surface displays or returns financial amounts.
- **Non-regression bar:** `GetAccountBalanceIntent` never returns a numeric `ReturnsValue<Double>` when `biometricLockEnabled == true` or `hideBalances == true`; write-intent errors and `ScheduleReminderService` notifications never expose balances when hidden; `AuditLogView` uses `redactedSummary` when balances are masked.
- **Status:** active

## Explicit non-goals

### NG-01. Cloud sync, hosted backends, and multi-user collaboration
- **Why not now:** `bro-finance` is intentionally a single-user, local-first personal ledger; building a sync engine, backend server, or multi-user permission model adds major complexity, hosting overhead, and privacy exposure for zero current benefit.
- **Revisit when:** The owner needs real-time sync across multiple personal devices or explicitly decides to turn `bro-finance` into a shared/multi-user product.
- **Status:** active

### NG-02. Paid Apple Developer entitlements and App Store distribution
- **Why not now:** The app is tested and installed via free developer certificates and unsigned sideload IPAs with no plan to buy a paid Apple Developer membership; capabilities requiring paid entitlements (CloudKit, iCloud Drive containers, Push Notifications, App Store review workflows) break sideloaded builds.
- **Revisit when:** The owner explicitly adopts a paid Apple Developer account and authorizes entitlement-gated capabilities.
- **Status:** active
