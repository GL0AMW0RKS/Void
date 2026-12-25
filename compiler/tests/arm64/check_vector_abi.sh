#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -B - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1])
def write(name,r,nreg):
    (p/(name+'.vsi')).write_bytes(b'VSI64IR1'+struct.pack('<QQQ',len(r),nreg,1)+b''.join(struct.pack('<IIQQQ',*x) for x in r))
def vec(op,dst,base=0): return (op,dst,base,16|(16<<32),6)
write('vreg',[(1,0,0,0,0),vec(39,0),vec(38,0),(16,1,1,1,11),(29,2,1,3,0),(42,0,1,2,0)],3)
r=[(1,0,0,0,0)]+[(40,i,1,0,0) for i in range(8)]+[vec(39,8),(40,9,1,0,0)]
r += [(14,i,i,1,0) for i in range(8)]+[vec(38,8,8),(14,9,9,1,0)]
r += [(16,10,2,10,11),(29,11,1,3,0),(42,0,10,11,0)]
write('vstack',r,12)
write('vleaf',[(1,0,0,0,0),vec(39,0),(41,0,0,0,0)],1)
write('bad_vector',[(1,0,0,0,0),(39,0,0,8|(8<<32),6),(41,0,0,0,0)],1)
(p/'oracle.c').write_text("""
typedef long V __attribute__((vector_size(16)));
extern V vreg(V);
extern V vstack(double,double,double,double,double,double,double,double,V,double);
extern V vleaf(V);
V helper_reg(V x){return x+(V){1,2};}
V helper_stack(double d0,double d1,double d2,double d3,double d4,double d5,double d6,double d7,V x,double d8){
 return d0==0.25&&d1==1.25&&d2==2.25&&d3==3.25&&d4==4.25&&d5==5.25&&d6==6.25&&d7==7.25&&d8==8.25?
 x+(V){3,4}:(V){-1,-1};
}
int main(void){V x={100,200},a=vreg(x),b=vstack(0.25,1.25,2.25,3.25,4.25,5.25,6.25,7.25,x,8.25),c=vleaf(x);
 return a[0]==101&&a[1]==202&&b[0]==103&&b[1]==204&&c[0]==100&&c[1]==200?0:1;}
""")
PY
printf '1 helper_reg\n2 helper_stack\n' > "$tmp/elf.map"
printf '1 _helper_reg\n2 _helper_stack\n' > "$tmp/macho.map"
compile=scripts/compile_state_ir_arm64.sh
if bash "$compile" "$tmp/bad_vector.vsi" "$tmp/bad.o" elf-object 2>/dev/null; then
    echo 'invalid vector accepted' >&2; exit 1
fi
for name in vreg vstack vleaf; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name" --symbols "$tmp/elf.map"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in vreg vstack vleaf; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name" --symbols "$tmp/macho.map"
    done
    clang -arch arm64 -O0 "$tmp/oracle.c" "$tmp/vreg.o" "$tmp/vstack.o" "$tmp/vleaf.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then "$tmp/run"; echo 'PASS: native fixed Q-vector register/stack arguments and 128-bit returns'; fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-vreg.o" "$tmp/elf-vstack.o" "$tmp/elf-vleaf.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo 'PASS: emulated fixed Q-vector ABI'
fi
echo 'PASS: vector ELF object generation and malformed descriptor rejection'
