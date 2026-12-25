#!/usr/bin/env bash
# End-to-end source/IR/optimizer and external relocation freshness regression.
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
    target=macho
    build_a64() {
        VOID_STATE_MACHINE_IR=1 VOID_STATE_TRACE_BACKEND=1 scripts/voidc build --arch=arm64 "$1" -o "$2" 2>"$3"
    }
    run_a64() { "$1"; }
    host_build() {
        nasm -f macho64 compiler/state/arm64/compiler_host.asm -o "$tmp/host.o" &&
        clang -arch x86_64 "$tmp/host.o" -o "$tmp/host"
    }
elif [[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] &&
     command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    target=elf
    # State object ABI: standalone test runner passes stdout fd (1), returns
    # the function status unchanged, and has no dependency on hosted C code.
    cat >"$tmp/runner.S" <<'ASM'
.text
.p2align 2
.globl main
.type main,%function
main:
    stp x29,x30,[sp,#-16]!
    mov w0,#1
    bl void_run_rows
    ldp x29,x30,[sp],#16
    ret
.size main,.-main
.section .note.GNU-stack,"",%progbits
ASM
    build_a64() {
        VOID_STATE_MACHINE_IR=1 VOID_STATE_TRACE_BACKEND=1 scripts/voidc build --target=linux --arch=arm64 --emit=object "$1" -o "$2.o" 2>"$3" &&
        aarch64-linux-gnu-gcc -static -no-pie "$tmp/runner.S" "$2.o" -o "$2"
    }
    run_a64() { qemu-aarch64 "$1"; }
    host_build() {
        nasm -f elf64 compiler/state/arm64/compiler_host.asm -o "$tmp/host.o" &&
        cc -no-pie "$tmp/host.o" -o "$tmp/host"
    }
else
    echo 'SKIP: native Apple Silicon or Linux x86-64 with cross-GCC and QEMU required'
    exit 0
fi
cat >"$tmp/bridge.void" <<'SRC'
state rows(g,id,v)
query best = min(v) by g[2] tie id
put rows[0] = (0,0,20 + 22)
put rows[1] = (0,1,3 * 17)
print(best(0))
rows[0].v = 99 % 64
print(best(0))
delete rows[0]
print(best(0))
dump rows
SRC
scripts/voidc build --arch=x86_64 "$tmp/bridge.void" -o "$tmp/x64"
build_a64 "$tmp/bridge.void" "$tmp/a64" "$tmp/trace"
grep -q 'State backend: VSI machine code' "$tmp/trace"
"$tmp/x64" >"$tmp/x64.out"
run_a64 "$tmp/a64" >"$tmp/a64.out"
cmp "$tmp/x64.out" "$tmp/a64.out"
# Independently exercise optimizer on the exact native frontend VSI; its
# successful reduction proves the driver did not merely use the fallback.
build/native/void-state-arm64 ir <"$tmp/bridge.void" >"$tmp/state.S" 3>"$tmp/bridge.vsi"
if [[ $target == macho ]]; then
    nasm -f macho64 compiler/tests/arm64/optimizer_bridge_probe.asm -o "$tmp/probe.o"
    clang -arch x86_64 "$tmp/probe.o" -o "$tmp/probe"
else
    nasm -f elf64 compiler/tests/arm64/optimizer_bridge_probe.asm -o "$tmp/probe.o"
    cc -no-pie "$tmp/probe.o" -o "$tmp/probe"
fi
"$tmp/probe" <"$tmp/bridge.vsi" >"$tmp/counts.bin"
python3 -B - "$tmp/counts.bin" <<'PYCOUNT'
import struct,sys
before,after=struct.unpack("<QQ",open(sys.argv[1],"rb").read())
assert 0<after<before,(before,after)
print(f"PASS: actual frontend VSI optimized {before} -> {after} records")
PYCOUNT
# Same bridge must retain checked modulo even when its result is otherwise
# folded or dead: invalid divisor may not silently become zero.
cat >"$tmp/zero.void" <<'SRC'
state rows(g,id,v)
query best = min(v) by g[1] tie id
let z = 0
let a = 7 % z
print(1)
SRC
build_a64 "$tmp/zero.void" "$tmp/zero" "$tmp/zero.trace"
grep -q 'State backend: VSI machine code' "$tmp/zero.trace"
if run_a64 "$tmp/zero" >"$tmp/zero.out"; then
    echo 'FAIL: checked modulo by zero lost during optimization' >&2
    exit 1
fi
echo 'PASS: native Void source -> VSI -> effect-aware optimizer, x86 differential, dead modulo-by-zero rejection'

# Force original code offsets to change: two external calls preceded by
# redundant constants and a folded argument expression. Relocations must
# refer to actual BL placeholders in the *final* optimized code.
python3 -B - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1])
r=[(1,0,0,0,0),(2,0,40,0,0),(2,1,2,0,0),(3,0,0,1,0)]
r += [(2,2,n,0,0) for n in range(1,10)]
r += [(9,0,0,0,0),(11,1,7,1,0),(2,2,88,0,0),
      (9,0,1,0,0),(11,0,9,1,0),(7,0,0,0,0)]
(p/"reloc.vsi").write_bytes(b"VSI64IR1"+struct.pack("<QQQ",len(r),3,1)+
                             b"".join(struct.pack("<IIQQQ",*t) for t in r))
PY
host_build
"$tmp/host" <"$tmp/reloc.vsi" >"$tmp/code.bin" 3>"$tmp/fix.bin"
python3 -B - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1]); code=(p/"code.bin").read_bytes()
fix=list(struct.iter_unpack("<QQ",(p/"fix.bin").read_bytes()))
assert [s for _,s in fix]==[7,9],fix
assert fix[0][0]<fix[1][0] and fix[0][0]<256,fix
slots=[i for i in range(0,len(code),4) if struct.unpack_from("<I",code,i)[0]==0x94000000]
assert [o for o,_ in fix]==slots,(fix,slots)
PY
prefix=
[[ $target != macho ]] || prefix=_
printf '7 %shelper\n9 %ssecond\n' "$prefix" "$prefix" >"$tmp/symbols.tsv"
cat >"$tmp/helpers.S" <<ASM
.text
.p2align 2
.globl ${prefix}helper
${prefix}helper:
  add x0,x0,#1
  ret
.globl ${prefix}second
${prefix}second:
  add x0,x0,#2
  ret
ASM
if [[ $target == macho ]]; then
    clang -arch arm64 -c "$tmp/helpers.S" -o "$tmp/helpers.o"
    bash scripts/compile_state_ir_arm64.sh "$tmp/reloc.vsi" "$tmp/reloc" macho-executable \
        --symbols "$tmp/symbols.tsv" --link-input "$tmp/helpers.o"
else
    printf '\n.section .note.GNU-stack,"",%%progbits\n' >>"$tmp/helpers.S"
    bash scripts/compile_state_ir_arm64.sh "$tmp/reloc.vsi" "$tmp/reloc.o" elf-object \
        --symbols "$tmp/symbols.tsv"
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/reloc.o" "$tmp/helpers.S" -o "$tmp/reloc"
fi
rc=0
run_a64 "$tmp/reloc" || rc=$?
[[ $rc == 45 ]]
echo 'PASS: optimized external calls use fresh CALL26 offsets and native linked code returns 45'
