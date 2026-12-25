#!/usr/bin/env bash
# Install-time compilation of the State VSI host variants.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/native
case "$(uname -s)" in
 Darwin)
    if [[ $(uname -m) == arm64 ]]; then
        VOID_BOOTSTRAP_HOST=1 VOID_SYSTEM_LINK=1 scripts/voidc build --O0 --arch=arm64 compiler/state/arm64/vsi_native.void -o "$PWD/build/native/void-state-vsi-arm64"
    fi
    flags=(-f macho64)
    link=(-arch x86_64);;
 Linux) flags=(-f elf64); link=(-no-pie);;
 *) exit 2;;
esac
tmp=$(mktemp -d build/native/.vsi-host.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
for abi in 0 1; do
    nasm "${flags[@]}" -DVOID_A64_DARWIN_ABI="$abi" compiler/state/arm64/compiler_host.asm -o "$tmp/host.o"
    cc "${link[@]}" "$tmp/host.o" -o "$tmp/generate"
    mv "$tmp/generate" "build/native/void-state-vsi-x86-$abi"
done
