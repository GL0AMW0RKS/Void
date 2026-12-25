#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1])
# Save LR, call independent symbol, restore and return.
p.joinpath('call.bin').write_bytes(struct.pack('<4I',0xa9bf7bfd,0x94000000,0xa8c17bfd,0xd65f03c0))
# Symbol address via ADRP and ADD / load.
p.joinpath('data.bin').write_bytes(struct.pack('<4I',0x90000000,0x91000000,0xb9400000,0xd65f03c0))
PY
printf '4 helper call26\n' > "$tmp/call-elf.tsv"
printf '4 _helper call26\n' > "$tmp/call-macho.tsv"
printf '0 value page21\n4 value pageoff12\n' > "$tmp/data-elf.tsv"
printf '0 _value page21\n4 _value pageoff12\n' > "$tmp/data-macho.tsv"
for format in elf macho; do
 for name in call data; do
  scripts/package_arm64_object_native.sh "$tmp/$name.bin" "$tmp/$name-$format.o" "$format-object" --fixups "$tmp/$name-$format.tsv"
 done
done
python3 - "$tmp" <<'PY'
import struct,pathlib,sys
p=pathlib.Path(sys.argv[1])
for name in ('call','data'):
 for fmt in ('elf','macho'):
  data=p.joinpath(f'{name}-{fmt}.o').read_bytes()
  if fmt=='elf':
   assert data[:7]==b'\x7fELF\x02\x01\x01'
   assert struct.unpack_from('<HH',data,16)==(1,183)
   shoff,=struct.unpack_from('<Q',data,40)
   rel_off,rel_size=struct.unpack_from('<QQ',data,shoff+128+24)
   rs=[struct.unpack_from('<QQq',data,rel_off+i) for i in range(0,rel_size,24)]
   assert rs==([(4,(3<<32)|283,0)] if name=='call' else [(0,(3<<32)|275,0),(4,(3<<32)|277,0)]),rs
  else:
   assert struct.unpack_from('<IIII',data)==(0xfeedfacf,0x0100000c,0,1)
   ro,n=struct.unpack_from('<II',data,32+72+56)
   rel=[struct.unpack_from('<II',data,ro+8*i) for i in range(n)]
   assert rel==([(4,0x2d000001)] if name=='call' else [(4,0x4c000001),(0,0x3d000001)]),rel
print('PASS direct ELF/Mach-O headers and relocation records')
PY
printf 'int helper(void){ return 42; } int value=43;\n' > "$tmp/helper.c"
check_exit() {
 local want=$1; shift
 local got=0; "$@" || got=$?
 [[ "$got" == "$want" ]]
}
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
 for name in call data; do
  clang -arch arm64 "$tmp/$name-macho.o" "$tmp/helper.c" -o "$tmp/$name"
 done
 check_exit 42 "$tmp/call"
 check_exit 43 "$tmp/data"
 echo 'PASS directly written Mach-O objects link and execute natively'
elif [[ $(uname -s) == Linux && $(uname -m) == aarch64 ]]; then
 for name in call data; do
  cc "$tmp/$name-elf.o" "$tmp/helper.c" -o "$tmp/$name"
 done
 check_exit 42 "$tmp/call"
 check_exit 43 "$tmp/data"
 echo 'PASS directly written ELF objects link and execute natively'
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
 for name in call data; do
  aarch64-linux-gnu-gcc -static "$tmp/$name-elf.o" "$tmp/helper.c" -o "$tmp/$name"
 done
 check_exit 42 qemu-aarch64 "$tmp/call"
 check_exit 43 qemu-aarch64 "$tmp/data"
 echo 'PASS directly written ELF objects link and execute under QEMU'
fi
for fmt in elf macho; do
 for spec in '2 helper call26' '4 helper jump26' '4 helper call26
4 helper call26' '4 foo;bad call26' '16 helper call26'; do
  printf '%s\n' "$spec" > "$tmp/bad.tsv"
  if scripts/package_arm64_object_native.sh "$tmp/call.bin" "$tmp/invalid.o" "$fmt-object" --fixups "$tmp/bad.tsv"; then
   echo 'invalid direct object accepted' >&2; exit 1
  fi
  [[ ! -e "$tmp/invalid.o" ]]
 done
done
echo 'PASS malformed relocation rejection before output'
# Two separately exported functions inside one raw text blob, including a
# symbolic branch to the second definition (no undefined symbol involved).
python3 - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1])
p.joinpath('multi.bin').write_bytes(struct.pack('<6I',0xa9bf7bfd,0x94000000,0xa8c17bfd,0xd65f03c0,0xd2800540,0xd65f03c0))
PY
printf 'main 0 16\nhelper 16 8\n' > "$tmp/exports-elf.tsv"
printf '_main 0 16\n_helper 16 8\n' > "$tmp/exports-macho.tsv"
for fmt in elf macho; do
 scripts/package_arm64_code.sh "$tmp/multi.bin" "$tmp/multi-$fmt.o" "$fmt-object" --exports "$tmp/exports-$fmt.tsv" --fixups "$tmp/call-$fmt.tsv"
done
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
 clang -arch arm64 "$tmp/multi-macho.o" -o "$tmp/multi"
 check_exit 42 "$tmp/multi"
 nm "$tmp/multi-macho.o" | grep -q ' T _helper'
elif [[ $(uname -s) == Linux && $(uname -m) == aarch64 ]]; then
 cc "$tmp/multi-elf.o" -o "$tmp/multi"
 check_exit 42 "$tmp/multi"
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
 aarch64-linux-gnu-gcc -static "$tmp/multi-elf.o" -o "$tmp/multi"
 check_exit 42 qemu-aarch64 "$tmp/multi"
fi
for spec in 'main 0 16
main 16 8' 'main 0 16
other 12 8' 'main 2 12' 'main 0 25'; do
 printf '%s\n' "$spec" > "$tmp/bad-exports.tsv"
 if scripts/package_arm64_object_native.sh "$tmp/multi.bin" "$tmp/invalid.o" elf-object --exports "$tmp/bad-exports.tsv"; then
  echo 'invalid export table accepted' >&2; exit 1
 fi
 [[ ! -e "$tmp/invalid.o" ]]
done
echo 'PASS multi-export object and validated nonoverlapping text symbols'
