#!/usr/bin/env bash
# Internal, checked state IR entrypoint. Does not replace ordinary voidc.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# -lt 3 ]]; then
 echo "usage: $0 input.vsi output raw|elf-object|macho-object|macho-executable|elf-asm|macho-asm [--symbol name] [--symbols map.tsv] [--link-input path]" >&2
 exit 2
fi
input=$1; out=$2; format=$3; shift 3
symbol_map=
options=()
while [[ $# -gt 0 ]]; do
 [[ $# -ge 2 ]] || exit 2
 case "$1" in
 --symbols) [[ -z "$symbol_map" && -f "$2" ]] || exit 2; symbol_map=$2;;
 --symbol|--link-input) options+=("$1" "$2");;
 *) echo "unsupported IR packaging option: $1" >&2; exit 2;;
 esac
 shift 2
done
[[ -f $input ]] || { echo "missing IR input" >&2; exit 2; }
[[ ! -e $out || ! $input -ef $out ]] || { echo "output aliases input" >&2; exit 2; }
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
case "$format" in
 macho-object|macho-executable|macho-asm) target_abi=1;;
 *) target_abi=0;;
esac
native="$root/build/native/void-state-vsi-arm64"
host=$(uname -s); cpu=$(uname -m)
if [[ $host == Linux && ( $cpu == aarch64 || $cpu == arm64 ) ]]; then native="$root/build/native/void-state-vsi-linux-arm64"; fi
rc=77
if [[ ${VOID_STATE_VSI_NATIVE:-0} == 1 && ( $cpu == arm64 || $cpu == aarch64 ) ]]; then
    if [[ ! -x $native || ( $host == Darwin && -e $root/.git && $root/compiler/state/arm64/vsi_native.void -nt $native ) ]]; then
        [[ $host != Linux ]] || { echo 'Linux ARM64 native State VSI host is not installed' >&2; exit 2; }
        bash "$root/scripts/build_state_vsi_host.sh"
    fi
    rc=0
    "$native" "$target_abi" < "$input" > "$tmp/native.bin" 3> "$tmp/fixups.bin" || rc=$?
    if [[ $rc == 0 && ${VOID_STATE_TRACE_BACKEND:-0} == 1 ]]; then echo 'State VSI host: native ARM64' >&2; fi
fi
if [[ $rc == 77 ]]; then
    [[ ${VOID_ZERO_LEGACY:-0} != 1 ]] || { echo '[zero-legacy] refusing x86-64 VSI host fallback' >&2; exit 77; }
    [[ $host != Linux || ( $cpu != aarch64 && $cpu != arm64 ) ]] || { echo 'extended VSI ABI currently requires the x86-64 host' >&2; exit 77; }
    generate="$root/build/native/void-state-vsi-x86-$target_abi"
    if [[ ! -x $generate || ( -e $root/.git && -n $(find "$root/compiler/state/ir" "$root/compiler/state/arm64" -name '*.inc' -newer "$generate" -print -quit) ) ]]; then
        bash "$root/scripts/build_state_vsi_host.sh"
    fi
    "$generate" < "$input" > "$tmp/native.bin" 3> "$tmp/fixups.bin" || { echo "invalid or unsupported state IR" >&2; exit 1; }
elif [[ $rc != 0 ]]; then
    echo "invalid native scalar State IR" >&2; exit "$rc"
fi
# Convert the compiler-generated relocation pairs to validated target symbol
# names. The packager never accepts user-supplied offsets via this interface.
if [[ -s "$tmp/fixups.bin" || -n "$symbol_map" ]]; then
 [[ "$format" != raw && -n "$symbol_map" ]] || { echo "unresolved external calls require a symbol map and relocatable output" >&2; exit 2; }
 bytes=$(wc -c < "$tmp/fixups.bin" | tr -d '[:space:]')
 (( bytes % 16 == 0 )) || exit 2
 od -An -v -tu8 "$tmp/fixups.bin" > "$tmp/fixups.txt"
 awk '
   FILENAME == ARGV[1] {
     if (NF != 2 || $1 !~ /^(0|[1-9][0-9]*)$/ || length($1) > 10 || $1 + 0 > 4294967295 ||
         $2 !~ /^[a-zA-Z_][a-zA-Z_0-9]*$/ || $1 in names) exit 1
     names[$1] = $2
     next
   }
   NF == 0 { next }
   {
     if (NF != 2 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ || !($2 in names)) exit 1
     print $1, names[$2], "call26"
   }
 ' "$symbol_map" "$tmp/fixups.txt" > "$tmp/fixups.tsv" || { echo "invalid or incomplete external symbol map" >&2; exit 2; }
 options+=(--fixups "$tmp/fixups.tsv")
fi
case "$format" in
 raw) [[ ${#options[@]} == 0 ]] || exit 2; cp "$tmp/native.bin" "$out";;
 elf-object|macho-object|macho-executable|elf-asm|macho-asm)
   bash "$root/scripts/package_arm64_code.sh" "$tmp/native.bin" "$out" "$format" ${options[@]+"${options[@]}"}
   ;;
 *) echo "unsupported format: $format" >&2; exit 2;;
esac
