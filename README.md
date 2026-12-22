<h1 align="center">
  <br>
  <a href="https://github.com/LTY526/bro-finance">
    <img src="src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-finance.png" alt="bro-finance" width="180">
  </a>
  <br>
  bro-finance
  <br>
</h1>

<h4 align="center">A local-first personal finance ledger for iPhone, built natively with <a href="https://developer.apple.com/xcode/swiftui/" target="_blank">SwiftUI</a>.</h4>

<p align="center">
  <a href="#key-features">Key Features</a> •
  <a href="#screenshots">Screenshots</a> •
  <a href="#download">Download</a> •
  <a href="#documentation">Documentation</a> •
  <a href="#how-to-contribute">Contributing</a> •
  <a href="#credits">Credits</a>
</p>

<div align="center">

  [![GitHub Release](https://img.shields.io/github/v/release/LTY526/bro-finance?display_name=tag)](https://github.com/LTY526/bro-finance/releases/latest)
  [![Platform](https://img.shields.io/badge/iOS-26%2B-007AFF?logo=apple&logoColor=white)](https://developer.apple.com/ios/)
  [![Swift](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)](https://swift.org)
  [![Local-First](https://img.shields.io/badge/Storage-100%25%20Local--First-2E7D32)](docs/user-guide.md#back-up-your-data)

</div>

## Key Features

* **Fast transaction entry** – Native iOS 26 Expense, Income, and Transfer composer with Hero Amount, 4×4 contextual cent keypad (`00` / `.`), borderless Apple Calendar date picker, subcategories, tags, and bidirectional foreign currency conversion
* **Historical FX & live updates** – Daily USD-anchored exchange-rate history so past totals stay immutable (`Transaction date rate` default, toggleable to `Current rate`), pinned manual overrides, and optional keyless live rate sync via Frankfurter
* **Bill splitting & repayments** – Equal or custom friend splits with pending/settled/paid tracking, partial repayments, Home repayment feed rows, and one-tap undo
* **Credit cards & trackable loans** – Credit limit utilization bars, billing/due dates, and 3-mode loans (`Simple`, `Reducing balance` with daily/monthly-rest auto-interest, and `Flat rate / Rule of 78`) with dated balance sync adjustments and rate revisions
* **Budgets & Insights** – Overall and per-category monthly budgets, daily allowance, Income & Spending category breakdowns, 6/12-month cash flow charts, and configurable month start day (1–28)
* **Savings goals & overspend guard** – Multi-account virtual pots that reserve funds without altering balances, plus prompts before overspending reserved funds
* **Investments & balance history** – Dated valuation snapshots (`New value` or `Return %`) and interactive 12-period `W / M / Y` Net Worth and per-account history charts
* **Recurring & installments** – Scheduled transactions, Home **Due now** / **Upcoming** queues, optional reminders, and automatic posting
* **Transfer-as-Expense** – Optionally count transfers into Savings, Investment, or Loan accounts toward monthly spending and budgets
* **Receipts & gallery** – Attach photos, files, or VisionKit document scans stored locally in `Files › On My iPhone › bro-finance › Receipts/`
* **Apple Shortcuts** – Four App Intents (`Log Transaction`, `Open Add Transaction`, `Get Account Balance`, `Contribute to Savings Goal`) with privacy-lock enforcement
* **Themes & privacy** – Theme-reactive System / Light / Dark surfaces, 6 coordinated color presets (`Evergreen`, `Ocean`, `Indigo`, `Ember`, `Rose`, `Graphite`), Face ID / Passcode lock, and balance masking
* **Audit trail & automatic local backups** – Append-only local audit log (`audit-log.jsonl`) with per-transaction change history, change-aware rolling auto-backups (with optional Files mirror), mandatory pre-destructive safety snapshots, and versioned `.zip` (ledger + receipts + audit log) / `.json` / `.mmbak` backup & restore

## Screenshots

<details open>
  <summary>Dark Mode</summary>
  <br>
  <img src="docs/assets/screenshots/dark/home.png" alt="Home (Dark)" width="200">
  <img src="docs/assets/screenshots/dark/entry.png" alt="Add Transaction (Dark)" width="200">
  <img src="docs/assets/screenshots/dark/insights.png" alt="Insights & Budgets (Dark)" width="200">
  <img src="docs/assets/screenshots/dark/accounts.png" alt="Accounts & Net Worth (Dark)" width="200">
  <img src="docs/assets/screenshots/dark/split.png" alt="Repayment Sheet (Dark)" width="200">
  <img src="docs/assets/screenshots/dark/fx.png" alt="Historical FX & Live Rates (Dark)" width="200">
</details>

<details>
  <summary>Light Mode</summary>
  <br>
  <img src="docs/assets/screenshots/light/home.png" alt="Home (Light)" width="200">
  <img src="docs/assets/screenshots/light/entry.png" alt="Add Transaction (Light)" width="200">
  <img src="docs/assets/screenshots/light/insights.png" alt="Insights & Budgets (Light)" width="200">
  <img src="docs/assets/screenshots/light/accounts.png" alt="Accounts & Net Worth (Light)" width="200">
  <img src="docs/assets/screenshots/light/split.png" alt="Repayment Sheet (Light)" width="200">
  <img src="docs/assets/screenshots/light/fx.png" alt="Historical FX & Live Rates (Light)" width="200">
</details>

## Download

### SideStore / AltStore (Recommended)

Add the **Bro Apps** source URL in **SideStore → Sources → `+`** (or **AltStore → Browse → Sources → `+`**):

```text
https://raw.githubusercontent.com/LTY526/bro-apps-repo/main/source.json
```

### Build from Source

Open `bro-finance.xcodeproj` in Xcode (Swift 6.2+ / iOS 26 SDK+), select your development team under **Signing & Capabilities**, and press **Run**.

*Detailed sideloading, signing, and setup instructions can be found in [INSTALL.md](INSTALL.md).*

> [!NOTE]
> bro-finance is 100% local-first with no cloud sync or backend server. Your ledger (`ledger.json`) and receipts live on-device—use **Settings → Data & Backup** regularly to export a `.zip` backup.

## Documentation

| Document | Description |
| --- | --- |
| [User Guide](docs/user-guide.md) | Deep dive into all four tabs, bill splitting, loans, savings goals, Apple Shortcuts, and backups |
| [Installation Guide](INSTALL.md) | SideStore / AltStore, manual `.ipa` sideloading, and Xcode device installation |
| [Development Setup](DEVELOPMENT.md) | Building with XcodeGen, running unit/UI tests via `scripts/check.sh`, `.mmbak` CLI conversion, and publishing |
| [Architecture Overview](docs/architecture/overview.md) | Domain / Application / Infrastructure / App module map and data flow |
| [Verification Plan](project-plan.md) | Worked examples and test scenarios |

## How to Contribute

Interested in contributing? Here are a couple of ways you can help:

### 🐛 Reporting Bugs
- Check existing issues before opening a new one.
- Include your iOS version, app version, and clear reproduction steps.

### 🚀 Submitting Pull Requests
- Keep pull requests focused on a single feature or fix.
- Run `./scripts/check.sh` to verify unit and UI tests pass before opening a PR.
- See [CONTRIBUTING.md](CONTRIBUTING.md) and [DEVELOPMENT.md](DEVELOPMENT.md) for project conventions.

## Credits

bro-finance is built with:
- [SwiftUI](https://developer.apple.com/xcode/swiftui/) & [Swift Charts](https://developer.apple.com/documentation/charts)
- [SweetUI](src/App/Shared/SweetUI/SOURCE.md)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
