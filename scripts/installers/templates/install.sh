#!/usr/bin/env bash
# Void 1.1.4 Installer (macOS & Linux)
# Automatically detects and installs missing dependencies (cc, nasm, Rosetta 2 on Apple Silicon),
# builds the native Void compiler, and installs `voidc` into PATH.
set -euo pipefail

VERSION="1.1.4"
PREFIX="${VOID_HOME:-$HOME/.void}"
BIN_DIR=""
AUTO_YES=0
DRY_RUN=0
MODIFY_PATH=1
INSTALL_BIN=1

usage() {
    cat <<'EOF'
Void 1.1.4 Installer

Usage:
  ./install.sh [options]

Options:
  --prefix <dir>   Install directory (default: ~/.void)
  --bin-dir <dir>  Symlink directory for `voidc` (default: ~/.local/bin)
  -y, --yes        Non-interactive mode (accept defaults)
  --no-path        Do not modify shell profile PATH
  --dry-run        Check dependencies and print actions without modifying the system
  -h, --help       Show this help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --prefix) PREFIX="$2"; shift 2 ;;
        --bin-dir) BIN_DIR="$2"; shift 2 ;;
        -y|--yes) AUTO_YES=1; shift ;;
        --no-path) MODIFY_PATH=0; shift ;;
        --skip-bin) INSTALL_BIN=0; MODIFY_PATH=0; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
done

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
OS="$(uname -s)"
ARCH="$(uname -m)"

log()  { printf '\033[1;34m[void-install]\033[0m %s\n' "$*"; }
ok()   { printf '\033[1;32m[ok]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[warn]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2; exit 1; }

run_cmd() {
    if [[ $DRY_RUN -eq 1 ]]; then
        log "[dry-run] $*"
    else
        "$@"
    fi
}

need_sudo() {
    if [[ $(id -u) -eq 0 ]]; then
        "$@"
    elif command -v sudo >/dev/null 2>&1; then
        sudo "$@"
    else
        die "Root privileges required to run: $*"
    fi
}

install_nasm_from_source() {
    local nasm_ver="2.16.03"
    local url="https://www.nasm.us/pub/nasm/releasebuilds/${nasm_ver}/nasm-${nasm_ver}.tar.gz"
    local local_prefix="$HOME/.local"
    log "Building NASM ${nasm_ver} from source into ${local_prefix}..."
    if [[ $DRY_RUN -eq 1 ]]; then
        log "[dry-run] download ${url} and compile into ${local_prefix}/bin/nasm"
        return 0
    fi
    local tmp
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' RETURN
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$url" -o "$tmp/nasm.tar.gz"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$tmp/nasm.tar.gz" "$url"
    else
        die "Neither curl nor wget found; cannot download NASM."
    fi
    tar -xzf "$tmp/nasm.tar.gz" -C "$tmp"
    (
        cd "$tmp/nasm-${nasm_ver}"
        ./configure --prefix="$local_prefix" >/dev/null
        make -j"$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)" >/dev/null
        make install >/dev/null
    )
    export PATH="$local_prefix/bin:$PATH"
}

check_and_install_macos_deps() {
    # 1. Xcode Command Line Tools (cc, ld, ar)
    if ! command -v cc >/dev/null 2>&1 || ! xcode-select -p >/dev/null 2>&1; then
        log "Missing C toolchain (Xcode Command Line Tools). Triggering installation..."
        run_cmd xcode-select --install || true
        if [[ $DRY_RUN -eq 0 ]]; then
            warn "Please complete the Xcode Command Line Tools dialog if prompted, then re-run ./install.sh."
            exit 1
        fi
    else
        ok "C toolchain: $(command -v cc)"
    fi

    # 2. Rosetta 2 on Apple Silicon (needed for x86-64 bootstrap compiler)
    if [[ "$ARCH" == "arm64" ]]; then
        if ! arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
            log "Apple Silicon detected without Rosetta 2. Installing Rosetta 2..."
            run_cmd softwareupdate --install-rosetta --agree-to-license
        else
            ok "Rosetta 2: available"
        fi
    fi

    # 3. NASM
    export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
    if ! command -v nasm >/dev/null 2>&1; then
        log "NASM not found. Installing..."
        if command -v brew >/dev/null 2>&1; then
            run_cmd brew install nasm
        else
            warn "Homebrew not found; building NASM from official source tarball..."
            install_nasm_from_source
        fi
    fi
    if [[ $DRY_RUN -eq 0 ]]; then
        command -v nasm >/dev/null 2>&1 || die "NASM installation failed."
        ok "NASM: $(nasm -v)"
    fi
}

check_and_install_linux_deps() {
    export PATH="$HOME/.local/bin:/usr/local/bin:$PATH"
    local need_cc=0
    local need_nasm=0
    local need_clang=0
    command -v cc >/dev/null 2>&1 || need_cc=1
    command -v nasm >/dev/null 2>&1 || need_nasm=1
    command -v clang >/dev/null 2>&1 || need_clang=1

    if [[ $need_cc -eq 1 || $need_nasm -eq 1 || $need_clang -eq 1 ]]; then
        log "Installing missing Linux dependencies (cc=${need_cc}, nasm=${need_nasm}, clang=${need_clang})..."
        if command -v apt-get >/dev/null 2>&1; then
            run_cmd need_sudo apt-get update
            run_cmd need_sudo apt-get install -y gcc binutils nasm clang curl
        elif command -v dnf >/dev/null 2>&1; then
            run_cmd need_sudo dnf install -y gcc binutils nasm clang curl
        elif command -v yum >/dev/null 2>&1; then
            run_cmd need_sudo yum install -y gcc binutils nasm clang curl
        elif command -v pacman >/dev/null 2>&1; then
            run_cmd need_sudo pacman -Sy --noconfirm gcc binutils nasm clang curl
        elif command -v zypper >/dev/null 2>&1; then
            run_cmd need_sudo zypper install -y gcc binutils nasm clang curl
        elif command -v apk >/dev/null 2>&1; then
            run_cmd need_sudo apk add --no-cache gcc musl-dev binutils nasm clang curl bash
        else
            warn "No supported system package manager detected."
            if [[ $need_cc -eq 1 ]]; then
                die "Please install gcc or clang first."
            fi
            [[ $need_clang -eq 0 ]] || die "Please install clang for the AArch64 target runtime."
            if [[ $need_nasm -eq 1 ]]; then
                install_nasm_from_source
            fi
        fi
    fi

    if [[ $DRY_RUN -eq 0 ]]; then
        command -v cc >/dev/null 2>&1 || die "C compiler (cc) not found after install."
        command -v clang >/dev/null 2>&1 || die "clang not found after install."
        command -v nasm >/dev/null 2>&1 || install_nasm_from_source
        ok "C toolchain: $(command -v cc)"
        ok "NASM: $(nasm -v)"
    fi
}

log "Installing Void ${VERSION} on ${OS} (${ARCH})..."
case "$OS" in
    Darwin) check_and_install_macos_deps ;;
    Linux)  check_and_install_linux_deps ;;
    *)      die "Unsupported Unix OS: ${OS}. On Windows, run install.ps1 in PowerShell." ;;
esac

# Validate source kit layout
[[ -f "$SRC_DIR/scripts/voidc" && -d "$SRC_DIR/compiler" && -d "$SRC_DIR/stdlib" ]] || \
    die "Run install.sh from the extracted Void installer directory."

if [[ -z "$BIN_DIR" ]]; then
    if [[ -w "/usr/local/bin" && $PREFIX == "/usr/local/void" ]]; then
        BIN_DIR="/usr/local/bin"
    else
        BIN_DIR="$HOME/.local/bin"
    fi
fi

log "Installing Void files into ${PREFIX}..."
if [[ $DRY_RUN -eq 0 ]]; then
    mkdir -p "$PREFIX"
    # Copy everything except existing build outputs if installing to a different path
    if [[ "$(cd "$PREFIX" && pwd)" != "$SRC_DIR" ]]; then
        rm -rf "$PREFIX/compiler" "$PREFIX/stdlib" "$PREFIX/scripts" "$PREFIX/examples" "$PREFIX/docs" "$PREFIX/tools"
        for item in compiler stdlib scripts examples docs tools vscode-void LICENSE CHANGELOG.md README.md uninstall.sh; do
            if [[ -e "$SRC_DIR/$item" ]]; then
                cp -R "$SRC_DIR/$item" "$PREFIX/"
            fi
        done
    fi
    chmod +x "$PREFIX/scripts/voidc" "$PREFIX/scripts/"*.sh "$PREFIX/uninstall.sh" 2>/dev/null || true

    log "Building native Void compiler and lower backend..."
    (
        cd "$PREFIX"
        rm -f build/native/.installed
        bash scripts/build_unix.sh
        bash scripts/build_lower.sh
        if [[ $(uname -s) == Darwin ]]; then bash scripts/build_runtime.sh; else bash scripts/build_runtime.sh "$ARCH"; fi
        bash scripts/build_lower_arm64.sh
        bash scripts/build_native_linker.sh
        if [[ $(uname -s) == Darwin ]]; then bash scripts/build_x64_native.sh; fi
        bash scripts/build_arm64_state_frontend.sh
        bash scripts/build_state_native_runtime.sh
        bash scripts/build_state_vsi_host.sh
        scripts/voidc build tools/cli_main.void -o "build/native/void-tools-$ARCH"
    )

    log "Verifying installation..."
    ver="$("$PREFIX/scripts/voidc" version)"
    hello="$("$PREFIX/scripts/voidc" run "$PREFIX/examples/01_hello.void")"
    [[ "$hello" == "hello, void" ]] || die "Self-test failed: expected 'hello, void', got '$hello'"
    touch "$PREFIX/build/native/.installed"
    ok "Verified: ${ver} -> '${hello}'"

    if [[ -x "$PREFIX/scripts/install_editor_support.sh" ]]; then
        bash "$PREFIX/scripts/install_editor_support.sh" "$HOME" || true
    fi

    if [[ $INSTALL_BIN -eq 1 ]]; then
        mkdir -p "$BIN_DIR"
        cat >"$BIN_DIR/voidc" <<WRAPPER
#!/usr/bin/env bash
exec "$PREFIX/scripts/voidc" "\$@"
WRAPPER
        chmod +x "$BIN_DIR/voidc"
        ok "Installed launcher: ${BIN_DIR}/voidc -> ${PREFIX}/scripts/voidc"
    fi

    # Ensure BIN_DIR is in PATH in shell rc if needed
    if [[ $MODIFY_PATH -eq 1 ]]; then
        case ":$PATH:" in
            *":$BIN_DIR:"*) ;;
            *)
                rc_file="$HOME/.profile"
                if [[ "${SHELL:-}" == *zsh* ]]; then
                    rc_file="$HOME/.zshrc"
                elif [[ "${SHELL:-}" == *bash* ]]; then
                    rc_file="$HOME/.bashrc"
                fi
                export_line="export PATH=\"$BIN_DIR:\$PATH\""
                if [[ ! -f "$rc_file" ]] || ! grep -Fq "$BIN_DIR" "$rc_file"; then
                    printf '\n# Added by Void %s installer\n%s\n' "$VERSION" "$export_line" >> "$rc_file"
                    log "Added ${BIN_DIR} to PATH in ${rc_file}"
                fi
                warn "Open a new terminal or run: export PATH=\"$BIN_DIR:\$PATH\""
                ;;
        esac
    fi
else
    log "[dry-run] Would copy files to ${PREFIX}, build voidc, and link ${BIN_DIR}/voidc"
fi

cat <<EOF

Void ${VERSION} installed successfully!
Quick start:
  voidc version
  voidc new hello_app
  voidc run hello_app
  voidc test hello_app

To uninstall:
  ${PREFIX}/uninstall.sh
EOF
