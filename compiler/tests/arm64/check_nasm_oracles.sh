#!/usr/bin/env bash
# NASM equivalents of check_ir.c and check_emitter.c; no C harness compilation.
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for name in ir emitter select cfg; do
  if [[ $(uname -s) == Darwin ]]; then
    nasm -f macho64 "compiler/tests/arm64/check_${name}_asm.asm" -o "$tmp/$name.o"
    clang -arch x86_64 "$tmp/$name.o" -o "$tmp/$name"
  else
    nasm -f elf64 "compiler/tests/arm64/check_${name}_asm.asm" -o "$tmp/$name.o"
    cc -no-pie "$tmp/$name.o" -o "$tmp/$name"
  fi
  "$tmp/$name"
done
