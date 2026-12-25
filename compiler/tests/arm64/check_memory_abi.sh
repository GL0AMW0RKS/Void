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
def mem(ordinal,base,size,align,kind=4,members=0):
    return (38,ordinal,base,size|(align<<32),kind|(members<<32))
def bits(x): return struct.unpack('<Q',struct.pack('<d',x))[0]
# Small GP aggregate, HFA3, and large indirect copy, all register placement.
r=[(1,0,0,0,0)]+[(8,i,i,0,0) for i in range(3)]
r += [mem(0,0,12,4),mem(1,1,12,4,5,3),mem(2,2,24,8),(16,3,1,3,0),(7,0,3,0,0)]
write('regmem',r,4)
# Exhaust GP bank and leave only one FP slot; HFA3 must spill as a whole.
r=[(1,0,0,0,0)]+[(8,i,i,0,0) for i in range(3)]
r += [(2,3,11,0,0),(2,4,bits(3.25),0,0)]
r += [(14,i,3,0,0) for i in range(8)]+[(14,i+8,4,1,0) for i in range(7)]
r += [mem(15,1,12,4,5,3),(14,16,4,1,0),mem(17,0,12,4),mem(18,2,24,8),
      (16,5,2,19,0),(7,0,5,0,0)]
write('stackmem',r,6)
write('bad_align',[(1,0,0,0,0),(8,0,0,0,0),mem(0,0,12,3),(16,1,1,1,0),(7,0,1,0,0)],2)
write('bad_hfa',[(1,0,0,0,0),(8,0,0,0,0),mem(0,0,12,4,5,4),(16,1,1,1,0),(7,0,1,0,0)],2)
write('pool_overflow',[(1,0,0,0,0),(8,0,0,0,0),mem(0,0,2048,16),mem(1,0,24,8),(16,1,1,2,0),(7,0,1,0,0)],2)
(p/'oracle.c').write_text("""
typedef struct {unsigned a,b,c;} Small;
typedef struct {float a,b,c;} Hfa;
typedef struct {long a,b,c;} Big;
extern long regmem(Small*,Hfa*,Big*);
extern long stackmem(Small*,Hfa*,Big*);
static long check(Small s,Hfa h,Big b) {
    long ok=s.a==11 && s.b==22 && s.c==33 && h.a==1.25f && h.b==2.5f && h.c==3.75f &&
        b.a==101 && b.b==102 && b.c==103;
    /* Mutate callee-owned by-value copy, never caller's original. */
    volatile long *p=&b.a; *p=999;
    return ok?42:-1;
}
long helper_reg(Small s,Hfa h,Big b){return check(s,h,b);}
long helper_stack(long i0,long i1,long i2,long i3,long i4,long i5,long i6,long i7,
  double d0,double d1,double d2,double d3,double d4,double d5,double d6,Hfa h,double d7,Small s,Big b){
  return i0==11&&i1==11&&i2==11&&i3==11&&i4==11&&i5==11&&i6==11&&i7==11&&
    d0==3.25&&d1==3.25&&d2==3.25&&d3==3.25&&d4==3.25&&d5==3.25&&d6==3.25&&d7==3.25 ?
    check(s,h,b) : -2;
}
int main(void){Small s={11,22,33};Hfa h={1.25f,2.5f,3.75f};Big b={101,102,103};
  return regmem(&s,&h,&b)==42 && b.a==101 && stackmem(&s,&h,&b)==42 && b.a==101 ? 0:1;}
""")
PY
printf '1 helper_reg\n2 helper_stack\n' > "$tmp/elf.map"
printf '1 _helper_reg\n2 _helper_stack\n' > "$tmp/macho.map"
compile=scripts/compile_state_ir_arm64.sh
for bad in bad_align bad_hfa pool_overflow; do
    if bash "$compile" "$tmp/$bad.vsi" "$tmp/$bad.o" elf-object --symbols "$tmp/elf.map" 2>/dev/null; then
        echo "unexpected memory descriptor acceptance: $bad" >&2; exit 1
    fi
done
for name in regmem stackmem; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name" --symbols "$tmp/elf.map"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in regmem stackmem; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name" --symbols "$tmp/macho.map"
    done
    clang -arch arm64 -O0 "$tmp/oracle.c" "$tmp/regmem.o" "$tmp/stackmem.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then
        "$tmp/run"
        echo "PASS: native classifier-marshalled GP/HFA aggregates, overflowing aggregate stack and private large copy"
    fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-regmem.o" "$tmp/elf-stackmem.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo "PASS: emulated classifier-marshalled aggregates"
fi
echo "PASS: aggregate object generation and malformed descriptors rejected"
