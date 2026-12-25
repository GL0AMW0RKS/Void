#!/usr/bin/env bash
# NASM-only host generator and AArch64 assembly assertion runner; no C source.
set -euo pipefail
cd "$(dirname "$0")/../../.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
  echo 'Requires Apple Silicon macOS for native execution' >&2
  exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
nasm -f macho64 compiler/tests/arm64/check_native_cfg_asm.asm -o "$tmp/host.o"
clang -arch x86_64 "$tmp/host.o" -o "$tmp/generate"
for n in 0 1 2 7 100 65537; do
 "$tmp/generate" "$n" > "$tmp/code.bin"
 # Independent arithmetic oracle, equivalent to legacy C runner.
 expected=$((n*(n+1)/2))
 test -s "$tmp/code.bin"
 cat > "$tmp/run.S" <<ASM
.text
.p2align 2
.globl _main
_main:
 stp x29,x30,[sp,#-16]!
 bl generated
 movz x9,#$((expected & 65535))
 movk x9,#$(((expected >> 16) & 65535)),lsl #16
 movk x9,#$(((expected >> 32) & 65535)),lsl #32
 movk x9,#$(((expected >> 48) & 65535)),lsl #48
 cmp x0,x9
 cset w0,ne
 ldp x29,x30,[sp],#16
 ret
.p2align 2
generated:
.incbin "$tmp/code.bin"
ASM
 clang -arch arm64 "$tmp/run.S" -o "$tmp/run"
 /usr/bin/arch -arm64 "$tmp/run" || { echo "FAIL n=$n expected=$expected" >&2; exit 1; }
done
echo 'PASS: native ARM64 execution of six generated CFG programs (NASM oracle)'
