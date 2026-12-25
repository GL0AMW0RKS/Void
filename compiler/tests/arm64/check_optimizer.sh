#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin ]]; then
  nasm -f macho64 compiler/tests/arm64/optimizer_host.asm -o "$tmp/host.o"
  clang -arch x86_64 -Wall -Wextra -Werror compiler/tests/arm64/check_optimizer.c "$tmp/host.o" -o "$tmp/check"
else
  nasm -f elf64 compiler/tests/arm64/optimizer_host.asm -o "$tmp/host.o"
  cc -no-pie -Wall -Wextra -Werror compiler/tests/arm64/check_optimizer.c "$tmp/host.o" -o "$tmp/check"
fi
"$tmp/check" "$tmp/code.bin"
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
 cat > "$tmp/run.S" <<ASM
.text
.p2align 2
.globl _main
_main:
 stp x29,x30,[sp,#-16]!
 bl generated
 cmp x0,#43
 cset w0,ne
 ldp x29,x30,[sp],#16
 ret
.p2align 2
generated:
.incbin "$tmp/code.bin"
ASM
 clang -arch arm64 "$tmp/run.S" -o "$tmp/run"
 "$tmp/run"
 echo 'PASS: optimized native ARM64 execution'
fi
