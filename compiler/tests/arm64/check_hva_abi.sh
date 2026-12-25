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
def hva(op,dst,base,n): return (op,dst,base,n*16|(16<<32),7|(n<<32))
cases=[]
for n in range(1,5):
    name='hva'+str(n)
    r=[(1,0,0,0,0),hva(39,0,0,n),hva(38,0,0,n),(16,1,n,1,10+n),(49,0,0,n,0),(48,0,0,n,0)]
    write(name,r,2)
    if n==4:
        bad=r.copy();bad[-2]=(49,0,0,3,0);write('bad_result',bad,2)
    fields=','.join('v%d'%i for i in range(n))
    updates=';'.join(f'x.v{i} += (V){{{i+1},{i+2}}}' for i in range(n))
    init=','.join('{%d,%d}'%(i*10+1,i*10+2) for i in range(n))
    pred=' && '.join(f'{name}_out.v{i}[0]=={i*10+1+i+1} && {name}_out.v{i}[1]=={i*10+2+i+2}' for i in range(n))
    cases.append((f'typedef struct {{V {fields};}} H{n};\nextern H{n} {name}(H{n});\nH{n} helper_{name}(H{n} x){{{updates};return x;}}',
                  f'H{n} {name}_out={name}((H{n}){{{init}}});',pred))
r=[(1,0,0,0,0)]+[(40,i,1,0,0) for i in range(7)]+[hva(39,7,0,4),(40,8,1,0,0)]
r +=[(14,i,i,1,0) for i in range(7)]+[hva(38,7,7,4),(14,8,8,1,0)]
r +=[(16,9,5,9,14),(49,0,7,4,0),(48,0,7,4,0)]
write('stackhva',r,10)
write('bad_shape',[(1,0,0,0,0),(39,0,0,32|(16<<32),7|(3<<32)),(48,0,0,2,0)],1)
(p/'oracle.c').write_text('typedef long V __attribute__((vector_size(16)));\n'+'\n'.join(x[0] for x in cases)+"""
extern H4 stackhva(double,double,double,double,double,double,double,H4,double);
H4 helper_stack(double a,double b,double c,double d,double e,double f,double g,H4 x,double h){
 if(a!=0.5||b!=1.5||c!=2.5||d!=3.5||e!=4.5||f!=5.5||g!=6.5||h!=7.5)
   return (H4){{-1,-1},{-1,-1},{-1,-1},{-1,-1}};
 return helper_hva4(x);
}
int main(void){
"""+'\n'.join(x[1] for x in cases)+"""
 H4 st=stackhva(0.5,1.5,2.5,3.5,4.5,5.5,6.5,(H4){{1,2},{11,12},{21,22},{31,32}},7.5);
 return !(st.v0[0]==2&&st.v0[1]==4&&st.v1[0]==13&&st.v1[1]==15&&st.v2[0]==24&&st.v2[1]==26&&st.v3[0]==35&&st.v3[1]==37&&
 """+' && '.join(x[2] for x in cases)+');}')
PY
printf '1 helper_hva1\n2 helper_hva2\n3 helper_hva3\n4 helper_hva4\n5 helper_stack\n' > "$tmp/elf.map"
printf '1 _helper_hva1\n2 _helper_hva2\n3 _helper_hva3\n4 _helper_hva4\n5 _helper_stack\n' > "$tmp/macho.map"
compile=scripts/compile_state_ir_arm64.sh
for bad in bad_result bad_shape; do
    if bash "$compile" "$tmp/$bad.vsi" "$tmp/$bad.o" elf-object --symbols "$tmp/elf.map" 2>/dev/null; then
        echo "unexpected HVA acceptance: $bad" >&2; exit 1
    fi
done
for name in hva1 hva2 hva3 hva4 stackhva; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name" --symbols "$tmp/elf.map"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in hva1 hva2 hva3 hva4 stackhva; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name" --symbols "$tmp/macho.map"
    done
    clang -arch arm64 -O0 "$tmp/oracle.c" "$tmp/hva1.o" "$tmp/hva2.o" "$tmp/hva3.o" "$tmp/hva4.o" "$tmp/stackhva.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then
        "$tmp/run"
        echo 'PASS: native HVA1–4 128-bit vector argument and return, whole stack spill'
    fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-hva1.o" "$tmp/elf-hva2.o" "$tmp/elf-hva3.o" "$tmp/elf-hva4.o" "$tmp/elf-stackhva.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo 'PASS: emulated HVA fixed-vector ABI'
fi
echo 'PASS: HVA ELF object generation and malformed descriptor/result rejection'
