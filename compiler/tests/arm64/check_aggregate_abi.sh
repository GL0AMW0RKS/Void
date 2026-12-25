#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -B - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1])
def write(name,records,regs):
    (p/(name+".vsi")).write_bytes(b"VSI64IR1"+struct.pack("<QQQ",len(records),regs,1)+
                                  b"".join(struct.pack("<IIQQQ", *r) for r in records))
for name,bank,param,shape,symbol in [('pair',0,8,3,1),('hfa',1,12,4,2),('hfa32',2,25,5,3)]:
    r=[(1,0,0,0,0),(param,0,0,0,0),(param,1,1,0,0),
       (28,0,0,bank,0),(28,1,1,bank,1),(16,2,symbol,2,shape),
       (29,3,1,bank,0),(30,0,2,3,bank)]
    write(name,r,4)
    if bank==0:
        for bad,index,record in [
             ('duplicate-lane',4,(28,1,1,bank,0)),
             ('bad-result-bank',6,(29,3,1,1,0)),
             ('missing-call',5,(2,2,0,0,0))]:
            b=r.copy();b[index]=record;write(bad,b,4)
# Receive X8 pointer; forward it unchanged to external big-result helper.
write('big',[(1,0,0,0,0),(31,0,0,0,0),(8,1,0,0,0),
             (32,0,0,0,0),(28,0,1,0,0),(16,2,4,1,6),(33,0,0,0,0)],3)
write('bad-no-sret',[(1,0,0,0,0),(8,0,0,0,0),
                      (28,0,0,0,0),(16,1,4,1,6),(33,0,0,0,0)],2)
# Direct sret callee writes the caller buffer at offsets 0,8,16.
write('make',[(1,0,0,0,0),(31,0,0,0,0),(8,1,0,0,0),
              (2,2,42,0,0),(34,0,0,1,0),(34,0,0,2,8),
              (34,0,0,1,16),(33,0,0,0,0)],3)
(p/'oracle.c').write_text("""
typedef struct {long a,b;} Pair;
typedef struct {double a,b;} Hfa;
typedef struct {float a,b;} Hfa32;
typedef struct {long a,b,c;} Big;
extern Pair pair(Pair);
extern Hfa hfa(Hfa);
extern Hfa32 hfa32(Hfa32);
extern Big big(long);
extern Big make(long);
Pair helper_pair(Pair p) {return (Pair){p.a+1,p.b+2};}
Hfa helper_hfa(Hfa p) {return (Hfa){p.a+1.25,p.b+2.5};}
Hfa32 helper_hfa32(Hfa32 p) {return (Hfa32){p.a+1.25f,p.b+2.5f};}
Big helper_big(long x) {return (Big){x,x+1,x+2};}
int main(void) {
  Pair p=pair((Pair){10,20}); Hfa h=hfa((Hfa){1.5,2.25}); Hfa32 f=hfa32((Hfa32){1.5f,2.25f});
  Big b=big(17), m=make(19);
  return p.a==11 && p.b==22 && h.a==2.75 && h.b==4.75 && f.a==2.75f && f.b==4.75f &&
         b.a==17 && b.b==18 && b.c==19 && m.a==19 && m.b==42 && m.c==19 ? 0 : 1;
}
""")
PY
printf '1 helper_pair\n2 helper_hfa\n3 helper_hfa32\n4 helper_big\n' > "$tmp/elf.map"
printf '1 _helper_pair\n2 _helper_hfa\n3 _helper_hfa32\n4 _helper_big\n' > "$tmp/macho.map"
compile=scripts/compile_state_ir_arm64.sh
for name in duplicate-lane bad-result-bank missing-call bad-no-sret; do
    if bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" elf-object --symbols "$tmp/elf.map" 2>/dev/null; then
        echo "unexpected ABI acceptance: $name" >&2; exit 1
    fi
    [[ ! -e "$tmp/$name.o" ]]
done
for name in pair hfa hfa32 big make; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name" --symbols "$tmp/elf.map"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in pair hfa hfa32 big make; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name" --symbols "$tmp/macho.map"
    done
    clang -arch arm64 "$tmp/oracle.c" "$tmp/pair.o" "$tmp/hfa.o" "$tmp/hfa32.o" "$tmp/big.o" "$tmp/make.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then
        "$tmp/run"
        echo "PASS: native explicit GP pair/HFA2 F64/F32, X8 indirect return forwarding and writes"
    fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-pair.o" "$tmp/elf-hfa.o" "$tmp/elf-hfa32.o" "$tmp/elf-big.o" "$tmp/elf-make.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo "PASS: emulated explicit aggregate ABI"
fi
echo "PASS: explicit aggregate ABI object generation and invalid sequences rejected"
