#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
arch=$(uname -m)
sources=(compiler/tests/arm64/check_state_runtime.c compiler/state/arm64/state_runtime.S)
flags=(-std=c11 -O2 -Wall -Wextra -Werror)
if [[ "$arch" == arm64 || "$arch" == aarch64 ]]; then
    cc "${flags[@]}" "${sources[@]}" -o "$tmp/check"
    "$tmp/check" "$@"
elif [[ "$(uname -s)" == Linux ]] && command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static "${flags[@]}" "${sources[@]}" -o "$tmp/check"
    qemu-aarch64 "$tmp/check" "$@"
else
    echo "SKIP: ARM64 runtime requires a native runner or Linux cross-GCC + qemu-aarch64"
fi
