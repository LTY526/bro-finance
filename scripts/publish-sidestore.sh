#!/usr/bin/env bash
set -euo pipefail

# Publish an unsigned bro-finance .ipa to LTY526/bro-apps-repo.
# Usage: ./scripts/publish-sidestore.sh [path-to-ipa] [release-notes]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SOURCE_REPO="${BRO_APPS_REPO_DIR:-/Users/user/Documents/bro-apps-repo}"

if [ ! -x "$SOURCE_REPO/scripts/publish-app.py" ]; then
  echo "Error: bro-apps-repo not found at $SOURCE_REPO" >&2
  echo "Clone https://github.com/LTY526/bro-apps-repo or set BRO_APPS_REPO_DIR." >&2
  exit 1
fi

VERSION="$(grep -E 'MARKETING_VERSION:' "$ROOT_DIR/project.yml" | head -n1 | sed -E 's/.*"([^"]+)".*/\1/')"
DEFAULT_IPA="/Users/user/Documents/bro-finance/.audit/delivery/bro-finance-${VERSION}-unsigned.ipa"
IPA_PATH="${1:-$DEFAULT_IPA}"
NOTES="${2:-}"

if [ ! -f "$IPA_PATH" ]; then
  echo "Error: IPA not found at $IPA_PATH" >&2
  exit 1
fi

ICON_PATH="$ROOT_DIR/src/App/Resources/Assets.xcassets/AppIcon.appiconset/bro-finance.png"

exec "$SOURCE_REPO/scripts/publish-app.py" \
  --ipa "$IPA_PATH" \
  --icon "$ICON_PATH" \
  --notes "$NOTES"
