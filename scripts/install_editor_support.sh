#!/usr/bin/env bash
# Installs Void syntax highlighting for detected editors (VS Code, Cursor, Windsurf,
# Antigravity, Vim/Neovim) and registers .void / .vd file icons with the OS file manager
# (macOS Finder LaunchServices / Linux XDG MIME).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
EXT_SRC="$ROOT_DIR/vscode-void"
TARGET_HOME="${1:-$HOME}"
EXT_VER="1.0.1"

[[ -d "$EXT_SRC" ]] || exit 0

# 1. Auto-detect installed VS Code-family IDEs and install Void highlighting & icons
for editor_dir in \
    "$TARGET_HOME/.vscode" \
    "$TARGET_HOME/.vscode-insiders" \
    "$TARGET_HOME/.cursor" \
    "$TARGET_HOME/.windsurf" \
    "$TARGET_HOME/.antigravity" \
    "$TARGET_HOME/.trae" \
    "$TARGET_HOME/.kiro" \
    "$TARGET_HOME/.vscode-oss" \
    "$TARGET_HOME/.positron"; do
    if [[ -d "$editor_dir" ]]; then
        dest="$editor_dir/extensions/voidlang.void-lang-${EXT_VER}"
        mkdir -p "$editor_dir/extensions"
        rm -rf "$editor_dir/extensions/void-lang-"* "$editor_dir/extensions/voidlang.void-lang-"*
        cp -R "$EXT_SRC" "$dest"
        echo "[ok] Installed Void syntax & icons for $(basename "$editor_dir")"
    fi
done

# 2. Install Vim / Neovim syntax if present
if [[ -f "$EXT_SRC/vim/void.vim" ]]; then
    if command -v vim >/dev/null 2>&1 || [[ -d "$TARGET_HOME/.vim" ]]; then
        mkdir -p "$TARGET_HOME/.vim/syntax" "$TARGET_HOME/.vim/ftdetect"
        cp "$EXT_SRC/vim/void.vim" "$TARGET_HOME/.vim/syntax/void.vim"
        echo "au BufRead,BufNewFile *.void,*.vd set filetype=void" > "$TARGET_HOME/.vim/ftdetect/void.vim"
    fi
    if command -v nvim >/dev/null 2>&1 || [[ -d "$TARGET_HOME/.config/nvim" ]]; then
        mkdir -p "$TARGET_HOME/.config/nvim/syntax" "$TARGET_HOME/.config/nvim/ftdetect"
        cp "$EXT_SRC/vim/void.vim" "$TARGET_HOME/.config/nvim/syntax/void.vim"
        echo "au BufRead,BufNewFile *.void,*.vd set filetype=void" > "$TARGET_HOME/.config/nvim/ftdetect/void.vim"
    fi
fi

# 3. Register OS file manager icon for .void / .vd
OS="$(uname -s)"
if [[ "$OS" == "Darwin" && -d "$EXT_SRC/macos/VoidFileType.app" ]]; then
    LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    if [[ $(id -u) -eq 0 ]]; then
        APP_DEST="/Applications/VoidFileType.app"
    else
        mkdir -p "$TARGET_HOME/Applications"
        APP_DEST="$TARGET_HOME/Applications/VoidFileType.app"
    fi
    rm -rf "$APP_DEST"
    cp -R "$EXT_SRC/macos/VoidFileType.app" "$APP_DEST"
    chmod +x "$APP_DEST/Contents/MacOS/void-opener" 2>/dev/null || true
    if [[ -x "$LSREG" ]]; then
        "$LSREG" -f "$APP_DEST" || true
    fi
    killall Finder 2>/dev/null || true
    echo "[ok] Registered .void / .vd icon with macOS Finder ($APP_DEST)"
elif [[ "$OS" == "Linux" ]]; then
    MIME_DIR="$TARGET_HOME/.local/share/mime/packages"
    ICON_DIR="$TARGET_HOME/.local/share/icons/hicolor/scalable/mimetypes"
    mkdir -p "$MIME_DIR" "$ICON_DIR"
    cat >"$MIME_DIR/void-lang.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
  <mime-type type="text/x-void">
    <comment>Void source code</comment>
    <sub-class-of type="text/plain"/>
    <glob pattern="*.void"/>
    <glob pattern="*.vd"/>
    <icon name="text-x-void"/>
  </mime-type>
</mime-info>
XML
    cp "$EXT_SRC/images/void-icon.svg" "$ICON_DIR/text-x-void.svg"
    command -v update-mime-database >/dev/null 2>&1 && update-mime-database "$TARGET_HOME/.local/share/mime" || true
    command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t "$TARGET_HOME/.local/share/icons/hicolor" 2>/dev/null || true
    echo "[ok] Registered .void / .vd MIME type and icon for Linux file managers"
fi
