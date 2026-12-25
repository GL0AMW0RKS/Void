#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin ]]; then
    nasm -f macho64 compiler/tests/arm64/abi_layout_host.asm -o "$tmp/host.o"
    clang -arch x86_64 "$tmp/host.o" -o "$tmp/test"
else
    nasm -f elf64 compiler/tests/arm64/abi_layout_host.asm -o "$tmp/host.o"
    cc -no-pie "$tmp/host.o" -o "$tmp/test"
fi
"$tmp/test"
echo "PASS: explicit ELF/Darwin scalar/HFA/aggregate ABI layout planning, indirect copy/SRET, atomic rejection"
