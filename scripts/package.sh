#!/usr/bin/env bash
# Build a relocatable Unix source kit plus the Windows compiler objects.
set -euo pipefail
cd "$(dirname "$0")/.."
dest=${1:-dist}
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
[[ "$dest" != "$PWD" && "$dest" != / ]] || exit 2
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage"/{scripts,tools/state_bench,build/native}
bash scripts/assemble_win64.sh
cp build/obj/{main,parser,codegen,pe}.obj "$stage/"
cp -R compiler examples docs stdlib vscode-void "$stage/"
cp LICENSE NOTICE CHANGELOG.md install.sh install.ps1 uninstall.sh "$stage/"
chmod +x "$stage/install.sh" "$stage/uninstall.sh"
cp tools/{voidc_cli,cli_main}.void "$stage/tools/"
cp -R tools/state_bench/abi "$stage/tools/state_bench/"
cp scripts/{voidc,cli_commands.sh,host_entry.sh,build_unix.sh,build_lower.sh,build_state_adapter.sh,compile_state_adapter.sh,build_simple.bat,assemble_win64.sh,check_examples.sh,install_editor_support.sh} "$stage/scripts/"
chmod +x "$stage/scripts/install_editor_support.sh"
find "$stage" -name '__pycache__' -type d -prune -exec rm -rf {} +
find "$stage" -name '.DS_Store' -delete
cat >"$stage/README.md" <<'DOC'
# Void 1.1.0

## One-Command Install (Auto-Detects & Installs Dependencies)

### macOS & Linux
```bash
./install.sh
```
Automatically detects and installs missing dependencies (`cc`, `nasm`, and Rosetta 2 on Apple Silicon), builds the native Void compiler, verifies it, and adds `voidc` to your `PATH`.

### Windows (PowerShell)
```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```
Automatically checks/installs `nasm` and MSVC Build Tools (via `winget`), links `voidc.exe` from the bundled Win64 objects, verifies it, and adds it to your User `PATH`.

## Quick Start

```bash
voidc version
voidc run examples/01_hello.void
voidc new demo
voidc test demo
voidc run demo
voidc build --target=win demo -o demo.exe
```

See `docs/STANDARD_SEMANTICS.md` for the frozen 1.0 specification and `docs/PLATFORMS.md` for target and FFI details.
DOC
(cd "$stage" && bash scripts/build_unix.sh && bash scripts/build_lower.sh && scripts/voidc version)
[[ $("$stage/scripts/voidc" run "$stage/examples/01_hello.void") == 'hello, void' ]]
# Ship clean source, installers, and Win64 objects. Build host-specific executables on install.
rm -rf "$stage/build"
rm -rf "$dest"
mkdir -p "$dest"
cp -R "$stage/." "$dest/"

# Create ready-to-distribute archives alongside dist/
archive_root="$(dirname "$dest")"
tar_path="$archive_root/void-1.1.0.tar.gz"
zip_path="$archive_root/void-1.1.0.zip"
tmp_arc="$(mktemp -d)"
trap 'rm -rf "$stage" "$tmp_arc"' EXIT
cp -R "$dest" "$tmp_arc/void-1.1.0"
(cd "$tmp_arc" && tar -czf "$tar_path" void-1.1.0)
if command -v zip >/dev/null 2>&1; then
    rm -f "$zip_path"
    (cd "$tmp_arc" && zip -qr "$zip_path" void-1.1.0)
fi
echo "Void 1.1.0 installer kit ready:"
echo "  directory : $dest"
echo "  tar.gz    : $tar_path"
[[ -f "$zip_path" ]] && echo "  zip       : $zip_path" || true
