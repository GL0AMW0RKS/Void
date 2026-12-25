#!/usr/bin/env bash
# Void Uninstaller (macOS & Linux)
set -euo pipefail

PREFIX="${VOID_HOME:-$HOME/.void}"
BIN_LINK="${HOME}/.local/bin/voidc"

if [[ -f "$BIN_LINK" || -L "$BIN_LINK" ]]; then
    rm -f "$BIN_LINK"
    echo "Removed $BIN_LINK"
fi
if [[ ( -f "/usr/local/bin/voidc" || -L "/usr/local/bin/voidc" ) && -w "/usr/local/bin" ]]; then
    rm -f "/usr/local/bin/voidc"
    echo "Removed /usr/local/bin/voidc"
fi
if [[ -d "$PREFIX" ]]; then
    rm -rf "$PREFIX"
    echo "Removed $PREFIX"
fi
echo "Void uninstalled."
