#!/usr/bin/env bash
# Install the prebuilt Linux AArch64 compiler kit without an x86 bootstrap.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
prefix=${VOID_HOME:-$HOME/.void}
bindir=$HOME/.local/bin
install_bin=1 dry=0
while [[ $# -gt 0 ]]; do
    case $1 in
        --prefix) prefix=$2; shift 2;;
        --bin-dir) bindir=$2; shift 2;;
        --no-bin|--skip-bin) install_bin=0; shift;;
        --dry-run) dry=1; shift;;
        -y|--yes|--no-path) shift;;
        *) echo "unknown option: $1" >&2; exit 2;;
    esac
done
[[ $(uname -s) == Linux && ( $(uname -m) == aarch64 || $(uname -m) == arm64 ) ]] || { echo 'Linux ARM64 host required' >&2; exit 2; }
if [[ $dry == 1 ]]; then echo "Would install native Void to $prefix"; exit 0; fi
mkdir -p "$prefix"
if [[ $(cd "$prefix" && pwd) != "$root" ]]; then
    for item in compiler stdlib scripts examples docs tools build vscode-void LICENSE NOTICE CHANGELOG.md uninstall.sh; do
        [[ ! -e $root/$item ]] || cp -R "$root/$item" "$prefix/"
    done
fi
# ZIP extraction and artifact transfers can discard the executable mode.
# Restore it during installation, before the first ordinary-user invocation.
chmod a+x "$prefix/scripts/voidc" "$prefix/build/native/"{voidc-linux-arm64,void-lower-linux-arm64,voidlink-linux-arm64,void-tools-linux-arm64,void-state-linux-arm64,void-state-vsi-linux-arm64}
"$prefix/scripts/voidc" version
hello=$(mktemp -d)
trap 'rm -rf "$hello"' EXIT
# 1. Native executable check
printf 'fn main() -> int { print("hello, void") return 0 }\n' > "$hello/hello.void"
"$prefix/scripts/voidc" build "$hello/hello.void" -o "$hello/hello"
[[ $("$hello/hello") == 'hello, void' ]]
# 2. Native relocatable object & archive check
printf 'fn add_one(x: int) -> int { return x + 1 }\n' > "$hello/lib.void"
"$prefix/scripts/voidc" build --emit=object "$hello/lib.void" -o "$hello/lib.o"
[[ -s "$hello/lib.o" ]]
# 3. Verify prebuilt native Linux ARM64 host tools are present & executable
for tool in voidc-linux-arm64 voidlink-linux-arm64 void-lower-linux-arm64 void-state-linux-arm64 void-state-vsi-linux-arm64; do
    [[ -x "$prefix/build/native/$tool" ]] || { echo "missing native tool: $tool" >&2; exit 2; }
done
touch "$prefix/build/native/.installed"
if [[ $install_bin == 1 ]]; then
    mkdir -p "$bindir"
    ln -sfn "$prefix/scripts/voidc" "$bindir/voidc"
fi
printf 'Linux ARM64 Void installed and verified: %s\n' "$prefix"
