#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin ]]; then
 nasm -f macho64 compiler/tests/arm64/allocated_host.asm -o "$tmp/host.o"
 clang -arch x86_64 "$tmp/host.o" -o "$tmp/generate"
else
 nasm -f elf64 compiler/tests/arm64/allocated_host.asm -o "$tmp/host.o"
 cc -no-pie "$tmp/host.o" -o "$tmp/generate"
fi
"$tmp/generate" > "$tmp/code.bin"
python3 - "$tmp/code.bin" <<'PY'
import struct,sys
b=open(sys.argv[1],'rb').read()
w=[x[0] for x in struct.iter_unpack('<I',b)]
assert w[0]==0xd10043ff, hex(w[0])
assert any(x & 0xffc00000 == 0xf9000000 for x in w)
assert any(x & 0xffc00000 == 0xf9400000 for x in w)
assert w[-2:]==[0x910043ff,0xd65f03c0]
print('PASS: allocated register moves, spill/reload and compact frame')
PY
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
 cat > "$tmp/run.S" <<ASM
.text
.p2align 2
.globl _main
_main:
 stp x29,x30,[sp,#-16]!
 bl generated
 cmp x0,#15
 cset w0,ne
 ldp x29,x30,[sp],#16
 ret
.p2align 2
generated:
.incbin "$tmp/code.bin"
ASM
 clang -arch arm64 "$tmp/run.S" -o "$tmp/run"
 "$tmp/run"
 echo 'PASS: native allocated ARM64 execution'
fi
