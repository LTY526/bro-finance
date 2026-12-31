# Static checks

Last reviewed: 2026-12-31
Entrypoint: `scripts/check.sh` (fast static checks only: `./scripts/check.sh --static-only`)

## Standard strict tooling

| Stack | Tool | Config | Mode |
| --- | --- | --- | --- |
| Swift 6 / iOS 26 | Xcode / Swift compiler | `project.yml` (`SWIFT_TREAT_WARNINGS_AS_ERRORS: YES`) | Warnings as errors |
| Swift (production `src/`) | SwiftLint | `.swiftlint.yml` | `--strict` error-only safety rules (zero style nitpicks) |
| Shell & Python scripts | `bash -n` + Python AST check | `scripts/check.sh` | Error-only syntax check |

## Custom invariant rules (`scripts/check-invariants.mjs`)

| ID | Rule (plain English) | Linked principle / goal | Status |
| --- | --- | --- | --- |
| SC-01 | Block UI design-token drift and hand-editing vendored `BroDesign` files | `DP-05`, `PG-03`, `SG-entry-and-privacy-ui-01` | active |
| SC-02 | Keep `Domain` and `Application` free of UI frameworks | `SG-ledger-engine-01` | active |
| SC-03 | Block paid Apple Developer entitlements and cloud/remote-push APIs | `DP-03`, `PG-03`, `NG-01`, `NG-02` | active |
| SC-04 | Restrict outbound networking to the opt-in Frankfurter FX service | `DP-03`, `SG-ledger-engine-02` | active |
| SC-05 | Block skipped or disabled tests without an explicit tracked reason | Test hygiene | active |
| SC-06 | Block new `Mock*`, `Stub*`, `Fake*`, or `URLProtocol` types outside `tests/Helpers/` | Test hygiene | active |
| SC-07 | Block `.tabBarMinimizeBehavior(.onScrollDown)` on FAB-bearing `TabView` shells | `DP-05`, `SG-entry-and-privacy-ui-01` | active |

### SC-01. Block UI design-token drift and hand-editing vendored `BroDesign` files
- **Why:** Keeps screens aligned with `bro-design` tokens and ensures vendored design files are always updated cleanly through `bro-design/scripts/sync.mjs`.
- **Bad:** `.foregroundStyle(.blue)` in a SwiftUI view, or manually editing `src/App/Shared/BroDesign/BroTokens.swift` so its SHA-256 differs from `bro-design.lock.json`.
- **Good:** `.foregroundStyle(BroColor.accent)`, and syncing `BroDesign` through `bro-design/scripts/sync.mjs`.
- **Enforced by:** `scripts/check-invariants.mjs` (verifies `bro-design.lock.json` hashes and invokes sibling `bro-design/scripts/audit-drift.mjs` when present)
- **Added from:** Initial bootstrap (`DP-05`, `PG-03`)
- **Status:** active

### SC-02. Keep `Domain` and `Application` free of UI frameworks
- **Why:** Keeps core ledger math, invariants, and commands pure, deterministic, and independent of SwiftUI/UIKit.
- **Bad:** `import SwiftUI` inside `src/Domain/Ledger.swift` or `src/Application/LedgerSession.swift`.
- **Good:** `import Foundation` in `src/Domain/`, and `import Domain` / `import Foundation` / `import Observation` in `src/Application/`.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`SG-ledger-engine-01`)
- **Status:** active

### SC-03. Block paid Apple Developer entitlements and cloud/remote-push APIs
- **Why:** Paid entitlements (`CloudKit`, `iCloud`, `aps-environment`) break free-certificate sideloading even though local Simulator builds still compile. Local notifications (`UNUserNotificationCenter`) remain fully allowed.
- **Bad:** `import CloudKit`, `registerForRemoteNotifications()`, or adding `aps-environment` / iCloud keys to `project.yml` or an `.entitlements` file.
- **Good:** Local persistence (`Application Support` / `Documents`) and local notifications via `UNUserNotificationCenter`.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`DP-03`, `PG-03`, `NG-01`, `NG-02`)
- **Status:** active

### SC-04. Restrict outbound networking to the opt-in Frankfurter FX service
- **Why:** Preserves the local-first, zero-leak guarantee by preventing unapproved network calls or shared cookie-storing `URLSession.shared` usage anywhere in the app.
- **Bad:** `URLSession.shared.data(from: url)` anywhere, or `URLSession`/`URLRequest` in a view, backup, or importer file.
- **Good:** Ephemeral, cookie-free `FXRateSyncService.makeEphemeralSession()` inside `src/Infrastructure/FX/FXRateSyncService.swift`.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Initial bootstrap (`DP-03`, `SG-ledger-engine-02`)
- **Status:** active

### SC-05. Block skipped or disabled tests without an explicit tracked reason
- **Why:** Prevents silently skipping failing or inconvenient tests across unit and UI suites.
- **Bad:** `@Test(.disabled()) func testLedger()` or `throw XCTSkip("flaky")` in `tests/`.
- **Good:** Running all tests unconditionally, or annotating an unavoidable temporary skip with `// tracked-skip: <issue-or-reason>`.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Test-hygiene retrofit
- **Status:** active

### SC-06. Block new `Mock*`, `Stub*`, `Fake*`, or `URLProtocol` types outside `tests/Helpers/`
- **Why:** Keeps tests exercising real `Domain`, `Application`, and `Infrastructure` stores on temporary directories rather than mocking internal layers. The single existing leaf HTTP stub (`MockFXURLProtocol` in `FXRateSyncServiceTests.swift`) is grandfathered; any new leaf-replay helper must live in `tests/Helpers/`.
- **Bad:** Adding `final class MockLedgerStore` inside `tests/ApplicationTests/`.
- **Good:** Running real `LedgerSession` and `LocalPurchaseStore` against temporary directories (`BRO_FINANCE_TEST_LEDGER`).
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Test-hygiene retrofit
- **Status:** active

### SC-07. Block `.tabBarMinimizeBehavior(.onScrollDown)` on FAB-bearing `TabView` shells
- **Why:** On iOS 26 hardware, `.tabBarMinimizeBehavior(.onScrollDown)` exposes no public collapse animation progress (causing ~1 s `UITabBar.hitTest` lag and stuck-collapsed desync against bottom-right floating `+` FABs).
- **Bad:** Applying `.tabBarMinimizeBehavior(.onScrollDown)` on `AppShell`'s `TabView`.
- **Good:** Keeping the always-visible native `TabView` with the `56×56 pt` `FloatingAddButton` positioned cleanly above it.
- **Enforced by:** `scripts/check-invariants.mjs`
- **Added from:** Harvest from `bro-design v0.1.7` hotfix revert (`D08`, `DP-05`)
- **Status:** active
