# How to Contribute

Thank you for your interest in contributing to **bro-finance**! Here are a few ways you can help:

## 🐛 Reporting Bugs

- Before opening a new issue, check existing issues to avoid duplicates.
- Include your **iOS version**, **app version** (or commit SHA), and clear steps to reproduce.
- Screenshots or redacted sample JSON/steps are always helpful (never share personal financial data or unmasked backups).

## 🚀 Submitting Pull Requests

- **Keep PRs focused**: target a single feature, fix, or refactor per pull request.
- For larger features or architectural changes, open an issue first to align on the design.
- If you modify [project.yml](project.yml), run `xcodegen generate` and include the updated project file.
- Run the test suite before submitting:
  ```bash
  ./scripts/check.sh -only-testing:BroFinanceTests
  ./scripts/check.sh
  ```
- Follow the existing module boundaries (`Domain` → `Application` → `Infrastructure` → `App`) described in [docs/architecture/overview.md](docs/architecture/overview.md).

## 📚 Documentation

- Update [docs/user-guide.md](docs/user-guide.md) when user-facing behavior changes.
- Update [docs/architecture/overview.md](docs/architecture/overview.md) when adding new modules, queries, commands, or test suites.
