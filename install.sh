#!/bin/bash
# Kazhi one-line installer:
#   curl -fsSL https://raw.githubusercontent.com/SezSab/kazhi/master/install.sh | bash
set -euo pipefail

REPO="https://github.com/SezSab/kazhi.git"
APP_DEST="/Applications/Kazhi.app"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Xcode command line tools are required. Install them with:"
    echo "  xcode-select --install"
    exit 1
fi

WORKDIR=$(mktemp -d)
trap 'rm -rf "$WORKDIR"' EXIT

echo "==> Cloning kazhi"
git clone --depth 1 "$REPO" "$WORKDIR/kazhi"

echo "==> Building (first build fetches dependencies, ~1-2 min)"
cd "$WORKDIR/kazhi"
./scripts/bundle.sh

echo "==> Installing to $APP_DEST"
if pgrep -x Kazhi >/dev/null 2>&1; then pkill -x Kazhi || true; sleep 1; fi
rm -rf "$APP_DEST"
cp -R build/Kazhi.app "$APP_DEST"
open "$APP_DEST"

echo
echo "Kazhi is installed and running (menu bar mic icon)."
echo "1. Add your Soniox API key in Settings (opens automatically on first run)."
echo "2. Grant Microphone access when prompted."
echo "3. Grant Accessibility (System Settings → Privacy & Security → Accessibility → Kazhi),"
echo "   then restart the app — required for typing into other apps."
echo "Default hotkey: Option+Space."
