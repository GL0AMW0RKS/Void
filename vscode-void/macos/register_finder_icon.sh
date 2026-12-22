#!/usr/bin/env bash
# Registers the Void (.void / .vd) file icon with macOS Finder (LaunchServices).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TARGET_DIR="$HOME/Applications"
TARGET_APP="$TARGET_DIR/VoidFileType.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

mkdir -p "$TARGET_DIR"
rm -rf "$TARGET_APP"
cp -R "$SCRIPT_DIR/VoidFileType.app" "$TARGET_APP"
chmod +x "$TARGET_APP/Contents/MacOS/void-opener"

"$LSREG" -f "$TARGET_APP"
echo "[ok] Registered Void (.void / .vd) icon with macOS LaunchServices."
echo "Restarting Finder to refresh icon cache..."
killall Finder 2>/dev/null || true
echo "[ok] Done! .void files in Finder now display the Void icon."
