#!/usr/bin/env bash
# Package verified raw AArch64 code via native object serialization or assembly output.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# -lt 3 ]]; then echo 'usage: package_arm64_code.sh raw output format [--symbol name | --exports TSV] [--fixups TSV] [--link-input path]' >&2; exit 2; fi
raw=$1; output=$2; format=$3; shift 3
symbol=
exports=
fixups=
inputs=()
while [[ $# -gt 0 ]]; do
  [[ $# -ge 2 ]] || exit 2
  case $1 in --symbol) symbol=$2;; --exports) exports=$2;; --fixups) fixups=$2;; --link-input) inputs+=("$2");; *) exit 2;; esac
  shift 2
done
[[ -f "$raw" && ( ! -e "$output" || ! "$raw" -ef "$output" ) ]] || exit 2
if [[ -n "$exports" ]]; then
    [[ "$format" == *-object && -z "$symbol" && -f "$exports" ]] || exit 2
fi
size=$(wc -c < "$raw" | tr -d '[:space:]')
[[ $size -gt 0 && $((size % 4)) == 0 ]] || { echo 'invalid machine code length' >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$raw" "$tmp/code.bin"
native_linker="$root/build/native/voidlink-arm64"
if [[ $(uname -s) == Linux && ( $(uname -m) == aarch64 || $(uname -m) == arm64 ) ]]; then native_linker="$root/build/native/voidlink-linux-arm64"; fi
case "$format" in
  macho-object|macho-executable|macho-asm) target=arm64-apple-macos11; symbol=${symbol:-_main};;
  elf-object|elf-asm) target=aarch64-linux-gnu; symbol=${symbol:-main};;
  elf-executable)
    [[ -z "$fixups" && ${#inputs[@]} == 0 && ( -z "$symbol" || "$symbol" == _start ) ]] || exit 2
    if [[ -x $native_linker && ${VOID_SYSTEM_LINK:-0} != 1 ]]; then
        "$native_linker" --raw-elf-executable "$tmp/code.bin" "$output"
        exit 0
    fi
    cat > "$tmp/image.asm" <<'ASM'
BITS 64
ORG 0x400000
db 0x7f,"ELF",2,1,1
times 16-($-$$) db 0
dw 2,183
dd 1
dq entry,64,0
dd 0
dw 64,56,2,0,0,0
dd 1,5
dq 0,0x400000,0x400000,finish-$$,finish-$$,0x1000
dd 0x6474e551,6
dq 0,0,0,0,0,16
times 4096-($-$$) db 0
entry: incbin "code.bin"
finish:
ASM
    (cd "$tmp"; nasm -f bin image.asm -o image)
    cp "$tmp/image" "$output"; chmod 755 "$output"; exit;;
  *) exit 2;;
esac
[[ "$symbol" =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ ]] || exit 2
if [[ "$format" == macho-executable ]]; then
    [[ $(uname -s) == Darwin && "$symbol" == _main ]] || exit 2
elif [[ ${#inputs[@]} != 0 ]]; then exit 2
fi
# Raw machine-code objects are written directly. Only final hosted Mach-O
# executable linking needs the platform linker/SDK; no target assembly step.
if [[ "$format" == *-object || "$format" == macho-executable ]]; then
    direct_format=$format
    [[ "$format" != macho-executable ]] || direct_format=macho-object
    if [[ -n "$exports" ]]; then options=(--exports "$exports"); else options=(--symbol "$symbol"); fi
    [[ -z "$fixups" ]] || options+=(--fixups "$fixups")
    bash "$root/scripts/package_arm64_object_native.sh" "$tmp/code.bin" "$tmp/code.o" "$direct_format" "${options[@]}"
    if [[ "$format" == macho-executable ]]; then
        direct=1
        for input in "${inputs[@]}"; do [[ $input == *.o || $input == *.a ]] || direct=0; done
        if [[ $direct == 1 && -x $native_linker && ${VOID_SYSTEM_LINK:-0} != 1 && -f $root/build/native/void-template-arm64-objects ]]; then
            rc=0
            "$native_linker" --macho-objects "$root/build/native/void-template-arm64-objects" "$output" "$tmp/code.o" "${inputs[@]}" >/dev/null || rc=$?
            if [[ $rc == 0 ]]; then exit 0; fi
            [[ $rc == 77 ]] || exit "$rc"
        fi
        clang -arch arm64 "$tmp/code.o" ${inputs[@]+"${inputs[@]}"} -o "$tmp/executable"
        cp "$tmp/executable" "$output"; chmod 755 "$output"
    else
        cp "$tmp/code.o" "$output"
    fi
    exit
fi
# Assembly output is self-contained so it may be included into a larger TU.
emit_slice() {
    if [[ "$format" == *-asm ]]; then
        od -An -v -tu1 -j "$1" -N "$2" "$tmp/code.bin" | awk 'NF { printf ".byte "; for(i=1;i<=NF;i++)printf "%s%s",(i>1?",":""),$i; print "" }'
    else
        printf '.incbin "code.bin", %d, %d\n' "$1" "$2"
    fi
}
# Text emits raw code between relocatable instructions. Reconstruct only
# the explicitly specified instruction, retaining its original registers.
{
    echo '.text'
    echo '.p2align 2'
    echo ".globl $symbol"
    [[ "$format" == elf-* ]] && echo ".type $symbol,%function"
    echo "$symbol:"
    cursor=0
    if [[ -n "$fixups" ]]; then
      [[ -f "$fixups" ]] || exit 2
      while read -r offset sym kind extra; do
        [[ -z "${offset:-}" ]] && continue
        [[ "$offset" =~ ^(0|[1-9][0-9]*)$ && ${#offset} -le 9 && "$sym" =~ ^[a-zA-Z_][a-zA-Z_0-9]*$ && -z "${extra:-}" ]] || exit 2
        (( offset >= cursor && offset % 4 == 0 && offset + 4 <= size )) || exit 2
        if (( offset > cursor )); then emit_slice "$cursor" "$((offset - cursor))"; fi
        # od emits individual bytes, independent of host byte order.
        read -r b0 b1 b2 b3 <<< "$(od -An -tu1 -j "$offset" -N 4 "$tmp/code.bin")"
        word=$((b0 | b1<<8 | b2<<16 | b3<<24))
        case "$kind" in
          call26) (( word == 0x94000000 )) || exit 2; echo "bl $sym";;
          jump26) (( word == 0x14000000 )) || exit 2; echo "b $sym";;
          page21)
            (( (word & 0xffffffe0) == 0x90000000 && (word & 31) != 31 )) || exit 2
            reg=$((word & 31))
            if [[ "$format" == elf-* ]]; then echo "adrp x$reg, $sym"; else echo "adrp x$reg, $sym@PAGE"; fi;;
          pageoff12)
            (( (word & 0xfffffc00) == 0x91000000 )) || exit 2
            rd=$((word & 31)); rn=$(((word >> 5) & 31))
            ((rd != 31 && rn != 31)) || exit 2
            if [[ "$format" == elf-* ]]; then echo "add x$rd, x$rn, :lo12:$sym"; else echo "add x$rd, x$rn, $sym@PAGEOFF"; fi;;
          *) exit 2;;
        esac
        cursor=$((offset+4))
      done < "$fixups"
    fi
    if (( size > cursor )); then emit_slice "$cursor" "$((size-cursor))"; fi
    if [[ "$format" == elf-* ]]; then
      echo ".size $symbol, .-$symbol"
      [[ "$format" == elf-object ]] && echo '.section .note.GNU-stack,"",%progbits' || true
    fi
} > "$tmp/code.S"
cp "$tmp/code.S" "$output"
