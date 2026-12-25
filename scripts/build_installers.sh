#!/usr/bin/env bash
# Build native double-clickable installers for Void 1.1.1:
#   - macOS : Void-1.1.1-macOS.pkg  (Installer.app GUI wizard, like Python)
#             Void-1.1.1-macOS.dmg  (Disk image wrapping the .pkg + uninstaller)
#   - Linux : Void-1.1.1-Linux.run  (Single-file self-extracting installer)
set -euo pipefail
export COPYFILE_DISABLE=1

cd "$(dirname "$0")/.."
VERSION="1.1.1"
OUT_DIR="${1:-$PWD}"
mkdir -p "$OUT_DIR"

# 1. Ensure fresh dist/ and void-1.1.1.tar.gz
bash scripts/package.sh dist

# 2. Build Linux single-file self-extracting installer (.run)
LINUX_RUN="$OUT_DIR/Void-${VERSION}-Linux.run"
cat >"$LINUX_RUN" <<'RUN_HEADER'
#!/usr/bin/env bash
# Void 1.1.1 Self-Extracting Installer for Linux / Unix
set -euo pipefail
echo "=== Void 1.1.1 Installer ==="
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
ARCHIVE_LINE="$(awk '/^__ARCHIVE_BELOW__$/{print NR + 1; exit 0;}' "$0")"
tail -n +"$ARCHIVE_LINE" "$0" | tar -xz -C "$TMP_DIR"
exec "$TMP_DIR/void-1.1.1/install.sh" "$@"
__ARCHIVE_BELOW__
RUN_HEADER
cat void-1.1.1.tar.gz >> "$LINUX_RUN"
chmod +x "$LINUX_RUN"
echo "[ok] Built Linux self-extracting installer: $LINUX_RUN"

# 3. Build macOS native .pkg and .dmg (only on Darwin)
if [[ "$(uname -s)" == "Darwin" ]]; then
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT

    # Payload root -> installs into /usr/local/void and /usr/local/bin/voidc
    PAYLOAD="$WORK/payload"
    SCRIPTS="$WORK/scripts"
    RES="$WORK/resources"
    mkdir -p "$PAYLOAD/usr/local/void" "$PAYLOAD/usr/local/bin" "$SCRIPTS" "$RES"

    cp -R dist/. "$PAYLOAD/usr/local/void/"
    # Pre-bundle native macOS binaries so Apple Silicon works immediately even offline
    mkdir -p "$PAYLOAD/usr/local/void/build/native"
    bash scripts/build_arm64_state_frontend.sh
    bash scripts/build_runtime.sh
    bash scripts/build_state_vsi_host.sh
    bash scripts/build_state_native_runtime.sh
    cp build/native/state-wrapper-{macho,elf}-arm64.o build/native/state-runtime-{macho,elf}-arm64.o "$PAYLOAD/usr/local/void/build/native/"
    if [[ $(uname -m) == arm64 ]]; then
        bash scripts/build_lower_arm64.sh
        bash scripts/build_native_linker.sh
        cp build/native/voidlink-arm64 build/native/void-template-arm64 build/native/void-template-arm64-threads build/native/void-template-arm64-objects build/native/void-template-arm64-objects-threads build/native/void-template-arm64-state build/native/void-template-arm64-state-threads build/native/runtime-elf-arm64.o build/native/syscalls-elf-arm64.o build/native/syscalls-elf-arm64-threads.o build/native/elf-start-arm64.o "$PAYLOAD/usr/local/void/build/native/"
    fi
    cp build/native/runtime-{arm64,x86_64}{,-threads}.o "$PAYLOAD/usr/local/void/build/native/"
    for bin in voidc-macos void-x64 void-template-x64 void-template-x64-threads void-win32 void-lower voidc-fused voidc-macos-arm64 void-lower-arm64 void-plan void-tools-arm64 void-state-arm64 void-state-vsi-arm64 void-state-vsi-x86-0 void-state-vsi-x86-1; do
        if [[ -f "build/native/$bin" ]]; then
            cp "build/native/$bin" "$PAYLOAD/usr/local/void/build/native/"
        fi
    done

    cat >"$PAYLOAD/usr/local/bin/voidc" <<'LAUNCHER'
#!/usr/bin/env bash
exec /usr/local/void/scripts/voidc "$@"
LAUNCHER
    chmod +x "$PAYLOAD/usr/local/bin/voidc" "$PAYLOAD/usr/local/void/scripts/voidc" "$PAYLOAD/usr/local/void/scripts/"*.sh

    # postinstall: auto-detect & install missing macOS dependencies (Rosetta 2, nasm) and build if needed
    cat >"$SCRIPTS/postinstall" <<'POSTINSTALL'
#!/usr/bin/env bash
set -euo pipefail
LOG="/tmp/void-install.log"
exec > >(tee -a "$LOG") 2>&1

echo "=== Void 1.1.1 macOS postinstall ($(date)) ==="
ARCH="$(uname -m)"
CONSOLE_USER="$(stat -f%Su /dev/console 2>/dev/null || echo "")"
export PATH="/usr/local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"

# 1. Install Rosetta 2 on Apple Silicon if missing
if [[ "$ARCH" == "arm64" ]]; then
    if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
        echo "Installing Rosetta 2..."
        /usr/sbin/softwareupdate --install-rosetta --agree-to-license || true
    fi
fi

# 2. Ensure NASM is installed (via Homebrew as console user, or fallback to source build)
if ! command -v nasm >/dev/null 2>&1; then
    BREW=""
    [[ -x /opt/homebrew/bin/brew ]] && BREW="/opt/homebrew/bin/brew"
    [[ -z "$BREW" && -x /usr/local/bin/brew ]] && BREW="/usr/local/bin/brew"
    if [[ -n "$BREW" && -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
        echo "Installing nasm via Homebrew as $CONSOLE_USER..."
        su - "$CONSOLE_USER" -c "\"$BREW\" install nasm" || true
    fi
fi

if ! command -v nasm >/dev/null 2>&1 && command -v cc >/dev/null 2>&1; then
    echo "Building NASM 2.16.03 from source..."
    TMP_NASM="$(mktemp -d)"
    if curl -fsSL "https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/nasm-2.16.03.tar.gz" -o "$TMP_NASM/nasm.tar.gz"; then
        tar -xzf "$TMP_NASM/nasm.tar.gz" -C "$TMP_NASM"
        (
            cd "$TMP_NASM/nasm-2.16.03"
            ./configure --prefix=/usr/local >/dev/null
            make -j"$(sysctl -n hw.ncpu 2>/dev/null || echo 2)" >/dev/null
            make install >/dev/null
        ) || true
    fi
    rm -rf "$TMP_NASM"
fi

# 3. Rebuild host binaries if nasm + cc are available (especially for Intel x86_64 Macs)
if command -v nasm >/dev/null 2>&1 && command -v cc >/dev/null 2>&1; then
    echo "Building native Void binaries for $ARCH..."
    (
        cd /usr/local/void
        bash scripts/build_unix.sh || true
        bash scripts/build_lower.sh || true
        bash scripts/build_runtime.sh || true
        bash scripts/build_lower_arm64.sh || true
        bash scripts/build_native_linker.sh || true
        bash scripts/build_x64_native.sh || true
        bash scripts/build_arm64_state_frontend.sh || true
    )
fi

chmod -R a+rX /usr/local/void
chmod +x /usr/local/bin/voidc /usr/local/void/scripts/voidc /usr/local/void/scripts/*.sh || true

# 4. Register macOS Finder .void icon (LaunchServices) and install editor highlighting
if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
    USER_HOME="$(dscl . -read "/Users/$CONSOLE_USER" NFSHomeDirectory 2>/dev/null | awk '{print $2}')"
    if [[ -n "$USER_HOME" && -d "$USER_HOME" ]]; then
        bash /usr/local/void/scripts/install_editor_support.sh "$USER_HOME" || true
        chown -R "$CONSOLE_USER" "$USER_HOME/.vscode/extensions/voidlang.void-lang-"* "$USER_HOME/.cursor/extensions/voidlang.void-lang-"* "$USER_HOME/.windsurf/extensions/voidlang.void-lang-"* "$USER_HOME/.antigravity/extensions/voidlang.void-lang-"* "$USER_HOME/.trae/extensions/voidlang.void-lang-"* "$USER_HOME/.kiro/extensions/voidlang.void-lang-"* "$USER_HOME/.vscode-oss/extensions/voidlang.void-lang-"* 2>/dev/null || true
    fi
else
    bash /usr/local/void/scripts/install_editor_support.sh "$HOME" || true
fi

echo "Void 1.1.1 installation complete."
exit 0
POSTINSTALL
    chmod +x "$SCRIPTS/postinstall"

    # Build component package
    COMP_PKG="$WORK/void-component.pkg"
    pkgbuild \
        --root "$PAYLOAD" \
        --scripts "$SCRIPTS" \
        --identifier "org.voidlang.voidc" \
        --version "$VERSION" \
        --install-location "/" \
        "$COMP_PKG" >/dev/null

    # Installer UI resources (Welcome, License, Conclusion)
    cat >"$RES/welcome.html" <<EOF
<!DOCTYPE html>
<html><body style="font-family: -apple-system, sans-serif; font-size: 13px;">
<h2>Welcome to Void ${VERSION}</h2>
<p>This installer installs the <b>Void ${VERSION}</b> programming language toolchain, standard library, and documentation into <code>/usr/local/void</code> and adds <code>voidc</code> to <code>/usr/local/bin</code>.</p>
<p>Missing dependencies (such as <b>Rosetta 2</b> on Apple Silicon and <b>NASM</b>) are detected and installed automatically.</p>
</body></html>
EOF

    cp LICENSE "$RES/license.txt"

    cat >"$RES/conclusion.html" <<EOF
<!DOCTYPE html>
<html><body style="font-family: -apple-system, sans-serif; font-size: 13px;">
<h2>Void ${VERSION} was installed successfully!</h2>
<p>Open <b>Terminal</b> and try:</p>
<pre style="background:#f4f4f4;padding:10px;border-radius:6px;">voidc version
voidc new hello_app
voidc run hello_app</pre>
<p>Documentation is available in <code>/usr/local/void/docs/</code>.</p>
</body></html>
EOF

    cat >"$WORK/distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Void ${VERSION}</title>
    <welcome file="welcome.html"/>
    <license file="license.txt"/>
    <conclusion file="conclusion.html"/>
    <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
    <choices-outline>
        <line choice="default">
            <line choice="org.voidlang.voidc"/>
        </line>
    </choices-outline>
    <choice id="default"/>
    <choice id="org.voidlang.voidc" visible="false">
        <pkg-ref id="org.voidlang.voidc"/>
    </choice>
    <pkg-ref id="org.voidlang.voidc" version="${VERSION}" onConclusion="none">void-component.pkg</pkg-ref>
</installer-gui-script>
EOF

    MAC_PKG="$OUT_DIR/Void-${VERSION}-macOS.pkg"
    productbuild \
        --distribution "$WORK/distribution.xml" \
        --resources "$RES" \
        --package-path "$WORK" \
        "$MAC_PKG" >/dev/null
    echo "[ok] Built macOS graphical installer: $MAC_PKG"

    # Wrap .pkg + clickable uninstaller into a .dmg disk image
    DMG_STAGE="$WORK/dmg_stage"
    mkdir -p "$DMG_STAGE"
    cp "$MAC_PKG" "$DMG_STAGE/Install Void ${VERSION}.pkg"
    cat >"$DMG_STAGE/Uninstall Void.command" <<'UNINST'
#!/usr/bin/env bash
set -euo pipefail
echo "Uninstalling Void from /usr/local/void and /usr/local/bin/voidc..."
sudo rm -rf /usr/local/void /usr/local/bin/voidc
echo "Void has been uninstalled. You may close this window."
UNINST
    chmod +x "$DMG_STAGE/Uninstall Void.command"
    cat >"$DMG_STAGE/README.txt" <<EOF
Void ${VERSION} for macOS
========================

1. Double-click "Install Void ${VERSION}.pkg" to install Void.
   (If macOS Gatekeeper warns about an unsigned developer, right-click the .pkg -> Open -> Open.)
2. Open Terminal and run:
   voidc version
   voidc new demo && voidc run demo
EOF

    MAC_DMG="$OUT_DIR/Void-${VERSION}-macOS.dmg"
    rm -f "$MAC_DMG"
    hdiutil create \
        -volname "Void ${VERSION}" \
        -srcfolder "$DMG_STAGE" \
        -ov -format UDZO \
        "$MAC_DMG" >/dev/null
    echo "[ok] Built macOS disk image: $MAC_DMG"
fi
