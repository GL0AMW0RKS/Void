#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin ]]; then
  nasm -f macho64 compiler/tests/arm64/emitter_host.asm -o "$tmp/emitter.o"
  clang -arch x86_64 -Wall -Wextra -Werror compiler/tests/arm64/check_emitter.c "$tmp/emitter.o" -o "$tmp/check"
else
  nasm -f elf64 compiler/tests/arm64/emitter_host.asm -o "$tmp/emitter.o"
  cc -Wall -Wextra -Werror compiler/tests/arm64/check_emitter.c "$tmp/emitter.o" -o "$tmp/check"
fi
"$tmp/check"
