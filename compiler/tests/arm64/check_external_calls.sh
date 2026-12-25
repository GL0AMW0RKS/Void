#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -B - "$tmp" <<'PY'
import struct,sys,pathlib
p=pathlib.Path(sys.argv[1])
def write(name,records,regs=3,blocks=2):
    (p/name).write_bytes(b"VSI64IR1"+struct.pack("<QQQ",len(records),regs,blocks)+
                         b"".join(struct.pack("<IIQQQ",*r) for r in records))
# External calls with arguments and a local jump sharing the relocation list.
records=[(1,0,0,0,0),(2,0,17,0,0),(5,0,1,0,0),(1,0,1,0,0),
         (9,0,0,0,0),(11,1,7,1,0),(9,0,1,0,0),(11,2,9,1,0),(7,0,2,0,0)]
write("calls.vsi",records)
for name,record in [
    ("bad-id",(11,1,1<<32,1,0)),("bad-argc",(11,1,7,0,0)),
    ("bad-reserved",(11,1,7,1,1)),("bad-dst",(11,8,7,1,0))]:
    b=records.copy();b[5]=record;write(name,b)
PY
printf '7 helper\n9 second\n' > "$tmp/elf.tsv"
printf '7 _helper\n9 _second\n' > "$tmp/macho.tsv"
printf '7 helper\n' > "$tmp/missing.tsv"
printf '7 helper\n9 second\n9 dup\n' > "$tmp/duplicate.tsv"
printf '7 helper\n9 ;bad\n' > "$tmp/invalid.tsv"
printf '7 helper\n9 second\n4294967296 invalid\n' > "$tmp/range.tsv"
printf 'long helper(long x){return x+23;} long second(long x){return x+2;}\n' > "$tmp/helper.c"
compile=scripts/compile_state_ir_arm64.sh
reject() {
    if bash "$compile" "$@" 2>/dev/null; then echo "unexpected success" >&2; exit 1; fi
    [[ ! -e "$2" ]]
}
reject "$tmp/calls.vsi" "$tmp/bad-raw" raw
reject "$tmp/calls.vsi" "$tmp/bad-no-map" elf-object
for map in missing duplicate invalid range; do
    reject "$tmp/calls.vsi" "$tmp/bad-$map" elf-object --symbols "$tmp/$map.tsv"
done
for name in bad-id bad-argc bad-reserved bad-dst; do
    reject "$tmp/$name" "$tmp/out-$name" elf-object --symbols "$tmp/elf.tsv"
done
bash "$compile" "$tmp/calls.vsi" "$tmp/calls.o" elf-object --symbols "$tmp/elf.tsv"
dump=$(command -v aarch64-linux-gnu-objdump || command -v objdump || true)
if [[ -n "$dump" ]] && "$dump" -r "$tmp/calls.o" > "$tmp/relocs" 2>/dev/null && ! grep -q UNKNOWN "$tmp/relocs"; then
    grep -q 'R_AARCH64_CALL26.*helper' "$tmp/relocs"
    grep -q 'R_AARCH64_CALL26.*second' "$tmp/relocs"
fi
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
    bash "$compile" "$tmp/calls.vsi" "$tmp/run" macho-executable --symbols "$tmp/macho.tsv" --link-input "$tmp/helper.c"
    rc=0; "$tmp/run" || rc=$?
    [[ $rc == 42 ]]
    echo "PASS: IR direct external calls resolve and execute natively on macOS"
elif [[ $(uname -s) == Linux ]] && command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/calls.o" "$tmp/helper.c" -o "$tmp/run"
    rc=0; qemu-aarch64 "$tmp/run" || rc=$?
    [[ $rc == 42 ]]
    echo "PASS: IR direct external calls resolve and execute under qemu"
fi
echo "PASS: unresolved raw calls, malformed mappings and invalid external IR rejected"
