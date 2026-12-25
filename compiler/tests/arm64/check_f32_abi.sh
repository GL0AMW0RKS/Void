#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -B - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1])
def write(name, records, regs):
    (p/name).write_bytes(b"VSI64IR1"+struct.pack("<QQQ",len(records),regs,1)+
                         b"".join(struct.pack("<IIQQQ",*r) for r in records))
# Two adjacent overflowing F32s prove Apple's packed stack differs from ELF.
# Next GP64/F64 overflow must align correctly after those.
for target,entries in [('macho',[(26,0),(26,4),(13,1),(13,2),(13,3)]),
                       ('elf',[(26,0),(26,8),(13,2),(13,3),(13,4)])]:
    r=[(1,0,0,0,0)]
    for i in range(8):
        r.extend([(8,2*i,i,0,0),(25,2*i+1,i,0,0)])
    for i,(op,loc) in enumerate(entries):
        r.append((op,16+i,loc,0,0))
    banks=[0,2]*8+[2,2,0,0,1]
    for i,bank in enumerate(banks):
        r.append((14,i,i,bank,0))
    r.extend([(16,21,3,21,2),(27,0,21,0,0)])
    write(target+".vsi",r,22)
write("leaf.vsi",[(1,0,0,0,0),(25,0,0,0,0),(27,0,0,0,0)],1)
write("indirect.vsi",[(1,0,0,0,0),(8,0,0,0,0),(25,1,0,0,0),
    (14,0,1,2,0),(15,2,0,1,2),(27,0,2,0,0)],3)
write("invalid-offset.vsi",[(1,0,0,0,0),(26,0,2,0,0),(27,0,0,0,0)],1)
write("elf-invalid-packed.vsi",[(1,0,0,0,0),(26,0,4,0,0),(27,0,0,0,0)],1)
params=", ".join(f"long i{i}, float f{i}" for i in range(8))+", float f8, float f9, long i8, long i9, double d"
vals=", ".join(f"{i+1}, {i+0.25}f" for i in range(8))+", 8.25f, 9.25f, 9, 10, 12.5"
pred=" && ".join(f"i{i}=={i+1} && f{i}=={i+0.25}f" for i in range(10))+" && d==12.5"
(p/"oracle.c").write_text(f"""
extern float forward({params});
extern float leaf(float);
extern float indirect(float (*fn)(float),float);
float helper({params}) {{ return {pred} ? 42.25f : -1.f; }}
static float twice(float x) {{ return x*2; }}
int main(void) {{ return forward({vals})==42.25f && leaf(-3.125f)==-3.125f && indirect(twice,21.125f)==42.25f ? 0 : 1; }}
""")
PY
compile=scripts/compile_state_ir_arm64.sh
printf '3 helper\n' > "$tmp/elf.tsv"
printf '3 _helper\n' > "$tmp/macho.tsv"
for name in invalid-offset elf-invalid-packed; do
    if bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" elf-object 2>/dev/null; then
        echo "invalid F32 stack offset accepted" >&2; exit 1
    fi
    [[ ! -e "$tmp/$name.o" ]]
done
bash "$compile" "$tmp/elf.vsi" "$tmp/elf.o" elf-object --symbol forward --symbols "$tmp/elf.tsv"
dump=$(command -v aarch64-linux-gnu-objdump || command -v objdump || true)
if [[ -n "$dump" ]] && "$dump" -r "$tmp/elf.o" > "$tmp/reloc" 2>/dev/null && ! grep -q UNKNOWN "$tmp/reloc"; then
    grep -q 'R_AARCH64_CALL26.*helper' "$tmp/reloc"
fi
if [[ $(uname -s) == Darwin ]]; then
    for name in leaf indirect; do
       bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name"
    done
    bash "$compile" "$tmp/macho.vsi" "$tmp/macho.o" macho-object --symbol _forward --symbols "$tmp/macho.tsv"
    clang -arch arm64 "$tmp/oracle.c" "$tmp/leaf.o" "$tmp/indirect.o" "$tmp/macho.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then
        "$tmp/run"
        echo "PASS: native F32 mixed register/packed stack, F32 return and indirect call"
    fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    for name in leaf indirect; do
       bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" elf-object --symbol "$name"
    done
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/leaf.o" "$tmp/indirect.o" "$tmp/elf.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo "PASS: emulated F32 mixed register/standard stack"
fi
echo "PASS: target-specific F32 stack alignment and ELF object generation"
