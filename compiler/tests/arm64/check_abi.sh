#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
case "$(uname -s)" in
 Darwin) nasm -f macho64 compiler/tests/arm64/abi_host.asm -o "$tmp/host.o"; clang -arch x86_64 "$tmp/host.o" -o "$tmp/generate";;
 Linux) nasm -f elf64 compiler/tests/arm64/abi_host.asm -o "$tmp/host.o"; cc -no-pie "$tmp/host.o" -o "$tmp/generate";;
esac
"$tmp/generate" > "$tmp/code.bin"
python3 - "$tmp/code.bin" <<'PY'
import struct,sys
words=[w for w, in struct.iter_unpack('<I',open(sys.argv[1],'rb').read())]
assert words[0] & 0xffc003ff == 0xd10003ff
frame=(words[0]>>10)&0xfff
assert frame>=560 and frame%16==0
assert 0xd63f0120 in words # blr x9
assert words[-1]==0xd65f03c0
assert words[-2] == 0x910003ff | frame<<10
print("PASS: AAPCS64 integer argument staging, aligned call frame and return")
PY
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
 cat > "$tmp/run.S" <<ASM
.text
.p2align 2
.globl _main
_main:
 stp x29,x30,[sp,#-16]!
 mov x29,sp
 sub sp,sp,#32
 adr x0,target
 mov x1,#1
 mov x2,#2
 mov x3,#3
 mov x4,#4
 mov x5,#5
 mov x6,#6
 mov x7,#7
 mov x9,#8
 str x9,[sp]
 mov x9,#9
 str x9,[sp,#8]
 mov x9,#10
 str x9,[sp,#16]
 bl generated
 add sp,sp,#32
 mov x9,sp
 cmp x29,x9
 b.ne failed
 cmp x0,#56
 cset w0,ne
 ldp x29,x30,[sp],#16
 ret
failed:
 mov w0,#1
 ldp x29,x30,[sp],#16
 ret
target:
 add x0,x0,x1
 add x0,x0,x2
 add x0,x0,x3
 add x0,x0,x4
 add x0,x0,x5
 add x0,x0,x6
 add x0,x0,x7
 ldr x9,[sp]
 add x0,x0,x9
 ldr x9,[sp,#8]
 add x0,x0,x9
 mov x12,#99
 mov x13,#99
 mov x14,#99
 mov x15,#99
 ret
.p2align 2
generated:
.incbin "$tmp/code.bin"
ASM
 clang -arch arm64 "$tmp/run.S" -o "$tmp/run"
 "$tmp/run"
 echo "PASS: native AAPCS64 integer call with stack parameters, caller clobbers and LR"
fi
