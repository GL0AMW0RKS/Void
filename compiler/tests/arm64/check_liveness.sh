#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin ]]; then
 nasm -f macho64 compiler/tests/arm64/liveness_host.asm -o "$tmp/test.o"
 clang -arch x86_64 "$tmp/test.o" -o "$tmp/test"
else
 nasm -f elf64 compiler/tests/arm64/liveness_host.asm -o "$tmp/test.o"
 cc -no-pie "$tmp/test.o" -o "$tmp/test"
fi
"$tmp/test"
echo 'PASS: loop liveness and conservative register allocation plan'
