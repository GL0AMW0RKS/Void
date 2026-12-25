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
def mem(op,dst,base,size,align,kind=4,members=0):
    return (op,dst,base,size|(align<<32),kind|(members<<32))
def signature(n,full=False):
    pre=[(1,0,0,0,0)]
    args=[]
    if full:
        for i in range(8):
            pre.append((40,i,0,0,0));args.append((14,i,i,0,0))
        for i in range(7):
            pre.append((40,i+8,1,0,0));args.append((14,i+8,i+8,1,0))
        pre.append(mem(39,15,0,12,4,5,3));args.append(mem(38,15,15,12,4,5,3))
        pre.append((40,16,1,0,0));args.append((14,16,16,1,0))
        pre.append(mem(39,17,0,12,4));args.append(mem(38,17,17,12,4))
        pre.append(mem(39,18,0,24,8));args.append(mem(38,18,18,24,8))
        return pre+args+[(16,19,n,19,0),(7,0,19,0,0)],20
    for i,(size,align,kind,count) in enumerate([(12,4,4,0),(12,4,5,3),(24,8,4,0)]):
        pre.append(mem(39,i,0,size,align,kind,count))
        args.append(mem(38,i,i,size,align,kind,count))
    return pre+args+[(16,3,n,3,0),(7,0,3,0,0)],4
r,n=signature(1);write('regparam',r,n)
r,n=signature(2,True);write('stackparam',r,n)
write('leafparam',[(1,0,0,0,0),mem(39,0,0,24,8),(35,1,0,0,16),(7,0,1,0,0)],2)
write('bad_mixed',[(1,0,0,0,0),(8,0,0,0,0),mem(39,1,0,12,4),(7,0,0,0,0)],2)
write('bad_paramalign',[(1,0,0,0,0),mem(39,0,0,12,3),(7,0,0,0,0)],1)
(p/'oracle.c').write_text("""
typedef struct {unsigned a,b,c;} Small;
typedef struct {float a,b,c;} Hfa;
typedef struct {long a,b,c;} Big;
extern long regparam(Small,Hfa,Big);
extern long stackparam(long,long,long,long,long,long,long,long,double,double,double,double,double,double,double,Hfa,double,Small,Big);
extern long leafparam(Big);
static long check(Small s,Hfa h,Big b) {
    return s.a==11 && s.b==22 && s.c==33 && h.a==1.25f && h.b==2.5f && h.c==3.75f &&
        b.a==101 && b.b==102 && b.c==103 ?42:-1;
}
long helper_reg(Small s,Hfa h,Big b){return check(s,h,b);}
long helper_stack(long i0,long i1,long i2,long i3,long i4,long i5,long i6,long i7,
 double d0,double d1,double d2,double d3,double d4,double d5,double d6,Hfa h,double d7,Small s,Big b){
 return i0==1&&i1==2&&i2==3&&i3==4&&i4==5&&i5==6&&i6==7&&i7==8&&
 d0==0.25&&d1==1.25&&d2==2.25&&d3==3.25&&d4==4.25&&d5==5.25&&d6==6.25&&d7==7.25 ?
 check(s,h,b):-2;
}
int main(void){Small s={11,22,33};Hfa h={1.25f,2.5f,3.75f};Big b={101,102,103};
 return regparam(s,h,b)==42 && stackparam(1,2,3,4,5,6,7,8,0.25,1.25,2.25,3.25,4.25,5.25,6.25,h,7.25,s,b)==42 &&
 leafparam(b)==103 && b.a==101 ?0:1;}
""")
PY
printf '1 helper_reg\n2 helper_stack\n' > "$tmp/elf.map"
printf '1 _helper_reg\n2 _helper_stack\n' > "$tmp/macho.map"
compile=scripts/compile_state_ir_arm64.sh
for bad in bad_mixed bad_paramalign; do
    if bash "$compile" "$tmp/$bad.vsi" "$tmp/$bad.o" elf-object 2>/dev/null; then
        echo "unexpected incoming ABI acceptance: $bad" >&2; exit 1
    fi
done
for name in regparam stackparam leafparam; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name" --symbols "$tmp/elf.map"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in regparam stackparam leafparam; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name" --symbols "$tmp/macho.map"
    done
    clang -arch arm64 -O0 "$tmp/oracle.c" "$tmp/regparam.o" "$tmp/stackparam.o" "$tmp/leafparam.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then
        "$tmp/run"
        echo "PASS: native incoming automatic GP/HFA/stack aggregate and indirect pointer forwarding"
    fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-regparam.o" "$tmp/elf-stackparam.o" "$tmp/elf-leafparam.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo "PASS: emulated incoming automatic aggregates"
fi
echo "PASS: incoming aggregate object generation and malformed signatures rejected"
