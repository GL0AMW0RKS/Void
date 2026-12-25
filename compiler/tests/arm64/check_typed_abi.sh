#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -B - "$tmp" <<'PY'
import pathlib, struct, sys
p=pathlib.Path(sys.argv[1])
def write(name,records,nregs):
    (p/name).write_bytes(b"VSI64IR1"+struct.pack("<QQQ",len(records),nregs,1)+b"".join(struct.pack("<IIQQQ", *x) for x in records))
# 10 GP + 10 FP inputs, interleaved. After bank 8, overflow in declaration order.
records=[(1,0,0,0,0)]
for i in range(10):
    records.append((8 if i<8 else 13,i*2,i if i<8 else (i-8)*2,0,0))
    records.append((12 if i<8 else 13,i*2+1,i if i<8 else (i-8)*2+1,0,0))
for i in range(20):
    records.append((14,i,i,i%2,0))
records.extend([(16,20,7,20,1),(17,0,20,0,0)])
write("forward.vsi", records,21)
# Independent FP leaf identity and a typed indirect call (target X0, argument D0).
write("leaf.vsi",[(1,0,0,0,0),(12,0,0,0,0),(17,0,0,0,0)],1)
write("indirect.vsi",[(1,0,0,0,0),(8,0,0,0,0),(12,1,0,0,0),
                      (14,0,1,1,0),(15,2,0,1,1),(17,0,2,0,0)],3)
# Malformed sequences: mixed legacy/typed; invalid param/bank; FP return bank.
for name,idx,bad in [
    ("bad-fp",2,(12,1,8,0,0)),("bad-stack",17,(13,16,56,0,0)),
    ("bad-bank",21,(14,0,0,3,0)),("mixed",22,(9,1,1,0,0)),
    ("bad-return",41,(16,20,7,20,15))]:
    mutated=records.copy();mutated[idx]=bad;write(name,mutated,21)
params=", ".join(f"long i{i}, double d{i}" for i in range(10))
vals=", ".join(f"{i+1}, {i+0.5}" for i in range(10))
pred=" && ".join(f"i{i}=={i+1} && d{i}=={i+0.5}" for i in range(10))
(p/"oracle.c").write_text(f"""
extern double forward({params});
extern double leaf(double);
extern double indirect(double (*fn)(double),double);
double helper({params}) {{ return {pred} ? 42.5 : -1.0; }}
static double twice(double x) {{ return x*2; }}
int main(void) {{
 return forward({vals}) == 42.5 && leaf(-3.125) == -3.125 && indirect(twice, 21.25)==42.5 ? 0 : 1;
}}
""")
PY
compile=scripts/compile_state_ir_arm64.sh
printf '7 helper\n' > "$tmp/elf.tsv"
printf '7 _helper\n' > "$tmp/macho.tsv"
for bad in bad-fp bad-stack bad-bank mixed bad-return; do
    if bash "$compile" "$tmp/$bad" "$tmp/out-$bad" elf-object --symbol forward --symbols "$tmp/elf.tsv" 2>/dev/null; then
        echo "invalid typed IR accepted: $bad" >&2; exit 1
    fi
    [[ ! -e "$tmp/out-$bad" ]]
done
case "$(uname -s)" in
Darwin)
    for name in leaf indirect; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name"
    done
    bash "$compile" "$tmp/forward.vsi" "$tmp/forward.o" macho-object --symbol _forward --symbols "$tmp/macho.tsv"
    clang -arch arm64 "$tmp/oracle.c" "$tmp/leaf.o" "$tmp/indirect.o" "$tmp/forward.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then
        "$tmp/run"
        echo "PASS: native mixed GP/F64 ABI (both register banks overflow, forwarding, F64 return, indirect call)"
    fi;;
Linux)
    for name in leaf indirect; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" elf-object --symbol "$name"
    done
    bash "$compile" "$tmp/forward.vsi" "$tmp/forward.o" elf-object --symbol forward --symbols "$tmp/elf.tsv"
    if command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
        aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/leaf.o" "$tmp/indirect.o" "$tmp/forward.o" -o "$tmp/run"
        qemu-aarch64 "$tmp/run"
        echo "PASS: emulated mixed GP/F64 ABI"
    else
        echo "SKIP: no cross-linker/emulator"
    fi;;
esac
echo "PASS: typed ABI invalid records rejected"
