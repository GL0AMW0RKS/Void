#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin ]]; then
    nasm -f macho64 compiler/tests/arm64/check_large_cfg_workspace.asm -o "$tmp/check.o"
    clang -arch x86_64 "$tmp/check.o" -o "$tmp/check"
else
    nasm -f elf64 compiler/tests/arm64/check_large_cfg_workspace.asm -o "$tmp/check.o"
    cc -no-pie "$tmp/check.o" -o "$tmp/check"
fi
"$tmp/check"
