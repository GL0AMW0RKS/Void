#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
PYTHONDONTWRITEBYTECODE=1 python3 - "$tmp" <<'PY'
import pathlib, struct, sys
sys.path.insert(0, "tools/experimental")
import arm64_object_writer as w
p = pathlib.Path(sys.argv[1])
# Save FP/LR, call an external helper, restore and return its result.
code = struct.pack("<IIII", 0xa9bf7bfd, 0x94000000, 0xa8c17bfd, 0xd65f03c0)
(p/"code.bin").write_bytes(code)
(p/"fixups.json").write_text('[[4, "_helper", "call26"]]')
(p/"call-macho.o").write_bytes(w.write_macho_object(code, "_main", [(4, "_helper", "call26")]))
elf = w.write_elf_object(code, "main", [(4, "helper", "call26")])
(p/"call-elf.o").write_bytes(elf)
assert elf[:7] == b"\x7fELF\x02\x01\x01"
assert struct.unpack_from("<HH", elf, 16) == (1, 183)
shoff = struct.unpack_from("<Q", elf, 40)[0]
rela_off = struct.unpack_from("<Q", elf, shoff + 2*64 + 24)[0]
assert struct.unpack_from("<QQq", elf, rela_off) == (4, (3<<32)|283, 0)
# External data address via ADRP + ADD pageoff, then load into W0.
addr = struct.pack("<IIII", 0x90000000, 0x91000000, 0xb9400000, 0xd65f03c0)
(p/"data-macho.o").write_bytes(w.write_macho_object(addr, "_main", [(0,"_value","page21"),(4,"_value","pageoff12")]))
(p/"data-elf.o").write_bytes(w.write_elf_object(addr, "main", [(0,"value","page21"),(4,"value","pageoff12")]))
# Linux syscall exit(42) direct executable.
bare = struct.pack("<III", 0xd2800540, 0xd2800ba8, 0xd4000001)
(p/"bare").write_bytes(w.write_elf_executable(bare))
exe = (p/"bare").read_bytes()
assert struct.unpack_from("<HHIQQ", exe, 16) == (2,183,1,0x401000,64)
assert exe[4096:] == bare
for candidate in [[(2,"_helper","call26")], [(4,"_helper","jump26")],
                  [(4,"_helper","call26"),(4,"_helper","call26")],
                  [(4,"","call26")]]:
    for writer in (w.write_macho_object, w.write_elf_object):
        try: writer(code, "main", candidate)
        except ValueError: pass
        else: raise AssertionError("invalid relocation accepted")
print("PASS: ELF/Mach-O object structures and relocation validation")
PY
chmod +x "$tmp/bare"
# Independently decode AArch64 ELF relocations where objdump supports ELF.
dump=$(command -v aarch64-linux-gnu-objdump || command -v objdump || true)
if [[ -n "$dump" ]] && "$dump" -r "$tmp/call-elf.o" > "$tmp/relocs" 2>/dev/null && ! grep -q UNKNOWN "$tmp/relocs"; then
    grep -q 'R_AARCH64_CALL26.*helper' "$tmp/relocs"
    "$dump" -r "$tmp/data-elf.o" > "$tmp/relocs"
    grep -q 'R_AARCH64_ADR_PREL_PG_HI21.*value' "$tmp/relocs"
    grep -q 'R_AARCH64_ADD_ABS_LO12_NC.*value' "$tmp/relocs"
    echo "PASS: external tool decoded ARM64 ELF relocations"
fi
printf '%s\n' 'int helper(void){return 42;}' 'int value=43;' > "$tmp/helper.c"
check_exit() {
    local expected="$1"; shift
    local rc=0
    "$@" || rc=$?
    [[ "$rc" == "$expected" ]] || { echo "expected exit $expected, got $rc" >&2; exit 1; }
}
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
    clang -arch arm64 "$tmp/call-macho.o" "$tmp/helper.c" -o "$tmp/run-call"
    clang -arch arm64 "$tmp/data-macho.o" "$tmp/helper.c" -o "$tmp/run-data"
    check_exit 42 "$tmp/run-call"
    check_exit 43 "$tmp/run-data"
    python3 -B tools/experimental/arm64_object_writer.py "$tmp/code.bin" "$tmp/cli-run" \
      --format macho-executable --fixups "$tmp/fixups.json" --link-input "$tmp/helper.c"
    check_exit 42 "$tmp/cli-run"
    echo "PASS: linked native Mach-O external call and data relocations"
elif [[ $(uname -s) == Linux && $(uname -m) == aarch64 ]]; then
    cc -no-pie "$tmp/call-elf.o" "$tmp/helper.c" -o "$tmp/run-call"
    cc -no-pie "$tmp/data-elf.o" "$tmp/helper.c" -o "$tmp/run-data"
    check_exit 42 "$tmp/run-call"
    check_exit 43 "$tmp/run-data"
    check_exit 42 "$tmp/bare"
    echo "PASS: native ARM64 ELF executable and linked relocation execution"
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/call-elf.o" "$tmp/helper.c" -o "$tmp/run-call"
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/data-elf.o" "$tmp/helper.c" -o "$tmp/run-data"
    check_exit 42 qemu-aarch64 "$tmp/run-call"
    check_exit 43 qemu-aarch64 "$tmp/run-data"
    check_exit 42 qemu-aarch64 "$tmp/bare"
    echo "PASS: emulated ARM64 ELF executable and linked relocation execution"
else
    echo "SKIP: no native ARM64 execution environment or cross-linker/emulator"
fi
# Production packaging path uses only the shell, target assembler/linker, and
# NASM for the freestanding Linux image (Python serializer above is reference).
if command -v clang >/dev/null && command -v nasm >/dev/null; then
    package=scripts/package_arm64_code.sh
    printf '4 helper call26\n' > "$tmp/elf.tsv"
    printf '4 _helper call26\n' > "$tmp/macho.tsv"
    "$package" "$tmp/code.bin" "$tmp/production-elf.o" elf-object --fixups "$tmp/elf.tsv"
    "$package" "$tmp/code.bin" "$tmp/production-macho.o" macho-object --fixups "$tmp/macho.tsv"
    printf '\000\000\000\220\000\000\000\221\000\000\100\271\300\003\137\326' > "$tmp/addr.bin"
    printf '0 value page21\n4 value pageoff12\n' > "$tmp/elf-data.tsv"
    printf '0 _value page21\n4 _value pageoff12\n' > "$tmp/macho-data.tsv"
    "$package" "$tmp/addr.bin" "$tmp/production-elf-data.o" elf-object --fixups "$tmp/elf-data.tsv"
    "$package" "$tmp/addr.bin" "$tmp/production-macho-data.o" macho-object --fixups "$tmp/macho-data.tsv"
    printf '\100\005\200\322\250\013\200\322\001\000\000\324' > "$tmp/bare.bin"
    "$package" "$tmp/bare.bin" "$tmp/production-bare" elf-executable
    cmp "$tmp/bare" "$tmp/production-bare"
    printf '2 helper call26\n' > "$tmp/bad.tsv"
    if "$package" "$tmp/code.bin" "$tmp/bad-output" elf-object --fixups "$tmp/bad.tsv"; then
      echo 'invalid linker relocation accepted' >&2; exit 1
    fi
    [[ ! -e "$tmp/bad-output" ]]
    if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
        "$package" "$tmp/code.bin" "$tmp/production-call" macho-executable --fixups "$tmp/macho.tsv" --link-input "$tmp/helper.c"
        "$package" "$tmp/addr.bin" "$tmp/production-data" macho-executable --fixups "$tmp/macho-data.tsv" --link-input "$tmp/helper.c"
        check_exit 42 "$tmp/production-call"
        check_exit 43 "$tmp/production-data"
        echo "PASS: native assembly packaging Mach-O executables (call and data)"
    elif [[ $(uname -s) == Linux && $(uname -m) == aarch64 ]]; then
        cc -no-pie "$tmp/production-elf.o" "$tmp/helper.c" -o "$tmp/production-call"
        cc -no-pie "$tmp/production-elf-data.o" "$tmp/helper.c" -o "$tmp/production-data"
        check_exit 42 "$tmp/production-call"
        check_exit 43 "$tmp/production-data"
        check_exit 42 "$tmp/production-bare"
        echo "PASS: native assembly packaging ELF executables"
    fi
    echo "PASS: native assembly object packaging and relocation checks"
else
    echo "SKIP: native packaging requires clang and nasm"
fi
