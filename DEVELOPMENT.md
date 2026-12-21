# Development Setup

## Requirements

- **macOS** with **Xcode** (Swift 6.2+ and iOS 26 SDK+)
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.44+** (only required when editing [project.yml](project.yml))
- **Python 3** (optional, for offline `.mmbak` conversion via [scripts/convert_mmbak.py](scripts/convert_mmbak.py))

## Quick Start

```bash
git clone https://github.com/LTY526/bro-finance.git
cd bro-finance
open bro-finance.xcodeproj
```

1. Choose the **bro-finance** scheme and an iOS 26+ iPhone simulator (or a physical iPhone with your team selected under **Signing & Capabilities**).
2. Press **Run** (`⌘R`).

The SwiftUI app bundles [SweetUI](src/App/Shared/SweetUI/SOURCE.md), and both `bro-finance.xcodeproj` and the [shared scheme](bro-finance.xcodeproj/xcshareddata/xcschemes/bro-finance.xcscheme) are checked in.

## Project Structure

- `Package.swift` — Local Swift package containing `Domain`, `Application`, and `Infrastructure`.
- `src/App/` — SwiftUI app target, views, shared UI components, receipt storage, and Apple Shortcuts (`AppIntents`).
- `tests/` — Unit tests (`DomainTests`, `ApplicationTests`, `InfrastructureTests`, `AppTests`) and sequential UI tests (`AppUITests`).
- `project.yml` — Source of truth for `xcodegen generate`.

See [docs/architecture/overview.md](docs/architecture/overview.md) for the full module map and data flow.

## Regenerating the Xcode Project

When you add/remove targets, build settings, or bump `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` in [project.yml](project.yml):

```bash
xcodegen generate
```

## Running Tests

Use [scripts/check.sh](scripts/check.sh) to run the test suite on an iOS 26+ iPhone simulator (prefers iPhone 18 Pro; override with `SIMULATOR_ID`):

```bash
# Unit tests only (fast)
./scripts/check.sh -only-testing:BroFinanceTests

# Full Debug suite (unit + sequential UI tests)
./scripts/check.sh

# Full Release suite
./scripts/check.sh -configuration Release
```

The runner disables parallel testing so UI tests execute reliably on a single simulator.

### Test Isolation (`BRO_FINANCE_TEST_LEDGER`)

The shared scheme sets `BRO_FINANCE_TEST_LEDGER=temporary` for test runs. When active, the app uses a temporary ledger file, temporary receipt storage, isolated Appearance and Privacy preferences, US locale initialization, disabled local reminders, and a suppressed Style Debug overlay.

## Offline Money Manager (`.mmbak`) Conversion

To inspect or convert a Realbyte Money Manager `.mmbak` SQLite backup to bro-finance schema v2 JSON from the command line:

```bash
python3 scripts/convert_mmbak.py path/to/backup.mmbak
```

## Publishing to SideStore / AltStore

To publish an unsigned `.ipa` to [LTY526/bro-apps-repo](https://github.com/LTY526/bro-apps-repo):

```bash
./scripts/publish-sidestore.sh [path-to-ipa] ["Release notes"]
```

By default, [scripts/publish-sidestore.sh](scripts/publish-sidestore.sh) looks for `bro-apps-repo` at `/Users/user/Documents/bro-apps-repo` (override with `BRO_APPS_REPO_DIR`) and reads `MARKETING_VERSION` from [project.yml](project.yml).
