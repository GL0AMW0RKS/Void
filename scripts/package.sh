#!/usr/bin/env bash
# Build a relocatable Unix source kit plus the Windows compiler objects.
set -euo pipefail
export COPYFILE_DISABLE=1
cd "$(dirname "$0")/.."
dest=${1:-dist}
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
[[ "$dest" != "$PWD" && "$dest" != / ]] || exit 2
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage"/{scripts,tools/state_bench,tools/experimental,tools/voidlink,build/native}
bash scripts/assemble_win64.sh
cp build/obj/{main,parser,codegen,pe}.obj "$stage/"
cp -R compiler examples docs stdlib vscode-void "$stage/"
cp LICENSE NOTICE CHANGELOG.md "$stage/"
# Installer templates live under scripts/installers; an explicit verified
# template directory can be used for custom distribution builds.
templates=${VOID_INSTALLER_TEMPLATE_DIR:-"$PWD/scripts/installers/templates"}
for installer in install.sh install.ps1 uninstall.sh; do
    [[ -f "$templates/$installer" ]] || {
        echo "Missing $templates/$installer. Set VOID_INSTALLER_TEMPLATE_DIR to a verified existing installer template directory." >&2
        exit 2
    }
    cp "$templates/$installer" "$stage/$installer"
done
# Build runtime variants during installation from the source kit.
if ! grep -q "scripts/build_runtime.sh" "$stage/install.sh"; then
    sed '/^[[:space:]]*bash scripts\/build_lower.sh[[:space:]]*$/a\
        if [[ $(uname -s) == Darwin ]]; then bash scripts/build_runtime.sh; else bash scripts/build_runtime.sh "$([[ $(uname -m) == aarch64 ]] && echo arm64 || uname -m)"; fi\
        bash scripts/build_lower_arm64.sh\
        bash scripts/build_native_linker.sh\
        bash scripts/build_x64_native.sh
' "$stage/install.sh" > "$stage/install.runtime.sh"
    mv "$stage/install.runtime.sh" "$stage/install.sh"
fi
# Build the native ARM64 State frontend at installation, after the bootstrap
# compiler is ready (lazy rebuild remains available for source kits).

chmod +x "$stage/install.sh" "$stage/uninstall.sh"
cp tools/{voidc_cli,cli_main}.void "$stage/tools/"
cp tools/voidlink/{native_arm64.void,archive.void,object.void,raw_object.void,elf_dynamic.void,elf_start_arm64.S,template_arm64.S,template_x64.S,hash_linux.S} "$stage/tools/voidlink/"
cp -R tools/state_bench/abi "$stage/tools/state_bench/"
cp tools/experimental/{arm64_state_frontend.py,arm64_object_writer.py,ARM64_STATE.md} "$stage/tools/experimental/"
cp scripts/{voidc,cli_commands.sh,host_entry.sh,build_unix.sh,build_lower.sh,build_runtime.sh,build_lower_arm64.sh,build_native_linker.sh,build_x64_native.sh,build_linux_arm64_host.sh,build_state_native_runtime.sh,install_linux_arm64.sh,build_arm64_state_frontend.sh,compile_state_ir_arm64.sh,build_state_vsi_host.sh,compile_neon_reduction_arm64.sh,package_arm64_code.sh,package_arm64_object_native.sh,check_state_arm64.sh,build_state_adapter.sh,compile_state_adapter.sh,build_simple.bat,assemble_win64.sh,check_examples.sh,install_editor_support.sh} "$stage/scripts/"
chmod +x "$stage/scripts/install_editor_support.sh"
find "$stage" -name '__pycache__' -type d -prune -exec rm -rf {} +
find "$stage" -name '.DS_Store' -delete
cat >"$stage/README.md" <<'DOC'
# Void 1.1.5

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
(cd "$stage" && bash scripts/build_unix.sh && bash scripts/build_lower.sh && bash scripts/build_arm64_state_frontend.sh && scripts/voidc version)
[[ $("$stage/scripts/voidc" run "$stage/examples/01_hello.void") == 'hello, void' ]]
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
    printf '1\n4\n5\n4\n2\n5\n' >"$stage/build/native/ratings.expected"
    "$stage/scripts/voidc" run --arch=arm64 "$stage/compiler/state/examples/ratings.void" >"$stage/build/native/ratings.actual"
    cmp "$stage/build/native/ratings.expected" "$stage/build/native/ratings.actual"
fi
# Ship clean source, installers, and Win64 objects. Build host-specific executables on install.
rm -rf "$stage/build"
if [[ -f build/native/voidc-x86.exe ]]; then
    mkdir -p "$stage/build/native"
    cp build/native/voidc-x86.exe "$stage/build/native/voidc-x86.exe"
fi
# Include a native ARM64 Linux kit when the release build provides one.
if [[ -x build/native/voidc-linux-arm64 ]]; then
    mkdir -p "$stage/build/native"
    cp build/native/{voidc-linux-arm64,void-lower-linux-arm64,voidlink-linux-arm64,void-tools-linux-arm64,void-state-linux-arm64,void-state-vsi-linux-arm64,runtime-elf-arm64.o,syscalls-elf-arm64.o,syscalls-elf-arm64-threads.o,elf-start-arm64.o,state-wrapper-elf-arm64.o,state-runtime-elf-arm64.o} "$stage/build/native/"
    # Native ARM64 Linux install must not attempt to bootstrap x86-64 binaries.
    sed '1a\
if [[ $(uname -s) == Linux && ( $(uname -m) == aarch64 || $(uname -m) == arm64 ) ]]; then exec bash "$(dirname "$0")/scripts/install_linux_arm64.sh" "$@"; fi
' "$stage/install.sh" > "$stage/install.native.sh"
    mv "$stage/install.native.sh" "$stage/install.sh"
    chmod +x "$stage/install.sh"
fi
rm -rf "$dest"
mkdir -p "$dest"
cp -R "$stage/." "$dest/"

# Create ready-to-distribute archives alongside dist/
archive_root="$(dirname "$dest")"
tar_path="$archive_root/void-1.1.5.tar.gz"
zip_path="$archive_root/void-1.1.5.zip"
tmp_arc="$(mktemp -d)"
trap 'rm -rf "$stage" "$tmp_arc"' EXIT
cp -R "$dest" "$tmp_arc/void-1.1.5"
(cd "$tmp_arc" && tar -czf "$tar_path" void-1.1.5)
if command -v zip >/dev/null 2>&1; then
    rm -f "$zip_path"
    (cd "$tmp_arc" && zip -qr "$zip_path" void-1.1.5)
fi
echo "Void 1.1.5 installer kit ready:"
echo "  directory : $dest"
echo "  tar.gz    : $tar_path"
[[ -f "$zip_path" ]] && echo "  zip       : $zip_path" || true
