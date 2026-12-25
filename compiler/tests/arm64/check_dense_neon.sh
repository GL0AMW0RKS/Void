#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
runner=
case "$(uname -m)" in
  arm64|aarch64)
    if command -v clang >/dev/null; then cc=(clang); else cc=(cc); fi;;
  x86_64|amd64)
    if command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
      cc=(aarch64-linux-gnu-gcc -static)
      runner=qemu-aarch64
    else echo 'SKIP: native ARM64 or cross-GCC and qemu-aarch64 required'; exit 0; fi;;
  *) echo 'SKIP: native ARM64 or Linux x86-64 cross host required'; exit 0;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"${cc[@]}" -I. -O2 compiler/tests/arm64/dense_neon_wrapper.S compiler/tests/arm64/check_dense_neon.c -o "$tmp/run"
if [[ -n "$runner" ]]; then "$runner" "$tmp/run"; else "$tmp/run"; fi
