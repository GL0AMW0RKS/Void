#!/usr/bin/env bash
# Direct ARM64 object serializer: checked text/fixups -> NASM data layout.
# No target assembler, C, Python or linker is required to write the object.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
[[ $# -ge 3 ]] || { echo 'usage: package_arm64_object_native.sh raw output elf-object|macho-object [--symbol name | --exports TSV] [--fixups TSV]' >&2; exit 2; }
raw=$1; out=$2; format=$3; shift 3
case "$format" in
 elf-object) symbol=main; mode=();;
 macho-object) symbol=_main; mode=(-DOBJECT_MACHO=1);;
 *) exit 2;;
esac
fixups=
exports=
explicit_symbol=0
while [[ $# -gt 0 ]]; do
 [[ $# -ge 2 ]] || exit 2
 case $1 in --symbol) symbol=$2; explicit_symbol=1;; --exports) exports=$2;; --fixups) fixups=$2;; *) exit 2;; esac
 shift 2
done
[[ -f "$raw" && ( ! -e "$out" || ! "$raw" -ef "$out" ) ]] || exit 2
[[ "$symbol" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || exit 2
[[ ${#symbol} -le 4096 ]] || exit 2
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$raw" "$tmp/code.bin"
size=$(wc -c < "$tmp/code.bin" | tr -d '[:space:]')
[[ "$size" =~ ^[0-9]+$ && ${#size} -le 9 ]] || exit 2
(( size > 0 && size % 4 == 0 )) || exit 2
# Optional text symbols: name offset size, ordered disjoint aligned ranges.
# Without the table the original single-export behavior remains unchanged.
symbols=()
: > "$tmp/symbols.inc"
: > "$tmp/native-symbols.tsv"
: > "$tmp/native-relocs.tsv"
if [[ -z "$exports" ]]; then
    symbols=("$symbol")
    printf 'OBJ_SYM 0,"%s",0,%d\n' "$symbol" "$size" > "$tmp/symbols.inc"
    printf '%s 0 %d\n' "$symbol" "$size" >> "$tmp/native-symbols.tsv"
else
    [[ "$explicit_symbol" == 0 && -f "$exports" ]] || exit 2
    prev=0
    n=0
    while read -r name offset bytes extra || [[ -n "${name:-}" ]]; do
        [[ -n "$name" ]] || continue
        [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && ${#name} -le 4096 &&
           "$offset" =~ ^(0|[1-9][0-9]*)$ && ${#offset} -le 9 &&
           "$bytes" =~ ^[1-9][0-9]*$ && ${#bytes} -le 9 && -z "$extra" ]] || exit 2
        (( offset % 4 == 0 && bytes % 4 == 0 && offset >= prev && offset+bytes <= size && n < 65535 )) || exit 2
        if (( n > 0 )); then
            for previous in "${symbols[@]}"; do [[ "$previous" != "$name" ]] || exit 2; done
        fi
        symbols+=("$name")
        printf 'OBJ_SYM %d,"%s",%d,%d\n' "$n" "$name" "$offset" "$bytes" >> "$tmp/symbols.inc"
        printf '%s %d %d\n' "$name" "$offset" "$bytes" >> "$tmp/native-symbols.tsv"
        n=$((n+1))
        prev=$((offset+bytes))
    done < "$exports"
    (( n > 0 )) || exit 2
fi
nexports=${#symbols[@]}
: > "$tmp/relocs.inc"
count=0
cursor=0
if [[ -n "$fixups" ]]; then
 [[ -f "$fixups" ]] || exit 2
 while read -r offset name kind extra || [[ -n "${offset:-}" ]]; do
  [[ -n "$offset" ]] || continue
  [[ "$offset" =~ ^(0|[1-9][0-9]*)$ && ${#offset} -le 9 && "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && ${#name} -le 4096 && -z "$extra" ]] || exit 2
  (( offset >= cursor && offset % 4 == 0 && offset + 4 <= size && count < 65535 )) || exit 2
  read -r b0 b1 b2 b3 <<< "$(od -An -tu1 -j "$offset" -N 4 "$tmp/code.bin")"
  word=$((b0 | b1<<8 | b2<<16 | b3<<24))
  pcrel=1
  case "$kind" in
   call26) (( word == 0x94000000 )) || exit 2; elf=283; macho=2;;
   jump26) (( word == 0x14000000 )) || exit 2; elf=282; macho=2;;
   page21) (( (word & 0xffffffe0) == 0x90000000 && (word & 31) != 31 )) || exit 2; elf=275; macho=3;;
   pageoff12)
     (( (word & 0xfffffc00) == 0x91000000 && (word & 31) != 31 && ((word >> 5) & 31) != 31 )) || exit 2
     elf=277; macho=4; pcrel=0;;
   *) exit 2;;
  esac
  idx=0
  while (( idx < ${#symbols[@]} )); do
   [[ "${symbols[idx]}" != "$name" ]] || break
   idx=$((idx+1))
  done
  if (( idx == ${#symbols[@]} )); then
   (( idx < 65535 )) || exit 2
   symbols+=("$name")
   printf 'OBJ_SYM %d,"%s",0,0\n' "$idx" "$name" >> "$tmp/symbols.inc"
   printf '%s 0 0\n' "$name" >> "$tmp/native-symbols.tsv"
  fi
  printf 'OBJ_REL %d,%d,%d,%d,%d\n' "$offset" "$idx" "$elf" "$macho" "$pcrel" >> "$tmp/relocs.inc"
  printf '%d %d %d %d %d\n' "$offset" "$idx" "$elf" "$macho" "$pcrel" >> "$tmp/native-relocs.tsv"
  count=$((count+1)); cursor=$((offset+4))
 done < "$fixups"
fi
awk '{lines[NR]=$0} END {for(i=NR;i>0;i--) print lines[i]}' "$tmp/relocs.inc" > "$tmp/relocs_desc.inc"
printf '%%define NSYMS %d\n%%define NEXPORTS %d\n%%define NRELOCS %d\n' "${#symbols[@]}" "$nexports" "$count" > "$tmp/manifest.inc"
native_linker="$root/build/native/voidlink-arm64"
if [[ $(uname -s) == Linux && ( $(uname -m) == aarch64 || $(uname -m) == arm64 ) ]]; then native_linker="$root/build/native/voidlink-linux-arm64"; fi
if [[ -x $native_linker && ${VOID_SYSTEM_LINK:-0} != 1 ]]; then
    "$native_linker" --raw-object "${format%-object}" "$out" "$tmp/code.bin" "$tmp/native-symbols.tsv" "$tmp/native-relocs.tsv"
    exit 0
fi
(cd "$tmp"; "${NASM:-nasm}" -f bin ${mode[@]+"${mode[@]}"} "$root/compiler/state/arm64/object_writer.asm" -o code.o)
cp "$tmp/code.o" "$out"
