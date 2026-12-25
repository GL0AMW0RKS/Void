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
def bits(x):return struct.unpack('<Q',struct.pack('<d',x))[0]
# Named GP/F64, followed by promoted variadic scalar pairs; enough to overflow
# both register banks on ELF, all unnamed stack on Darwin.
r=[(1,0,0,0,0),(2,0,77,0,0),(2,1,bits(9.25),0,0),(14,0,0,0,0),(14,1,1,1,0)]
# ARG sequence cannot interleave definitions; insert constants first.
r=r[:3]+[(2,2+i,int(i//2+1) if i%2==0 else bits(i//2+0.5),0,0) for i in range(20)]+r[3:]
r +=[(43,i+2,i+2,i%2,0) for i in range(20)]+[(16,22,1,22,0),(7,0,22,0,0)]
write('vout',r,23)
r=[(1,0,0,0,0),(40,0,0,0,0),(40,1,1,0,0)]+[(44,i+2,i%2,0,0) for i in range(20)]
r +=[(14,0,0,0,0),(14,1,1,1,0)]+[(43,i+2,i+2,i%2,0) for i in range(20)]+[(16,22,1,22,0),(7,0,22,0,0)]
write('vin',r,23)
write('bad_f32',[(1,0,0,0,0),(2,0,0,0,0),(43,0,0,2,0),(16,1,1,1,0),(7,0,1,0,0)],2)
write('bad_aftervar',[(1,0,0,0,0),(2,0,0,0,0),(43,0,0,0,0),(14,1,0,0,0),(16,1,1,2,0),(7,0,1,0,0)],2)
write('bad_param',[(1,0,0,0,0),(44,0,0,0,0),(40,1,0,0,0),(7,0,1,0,0)],2)
args=', '.join(f'{i+1}L,{i+0.5}' for i in range(10))
(p/'oracle.c').write_text(f"""
#include <stdarg.h>
extern long vout(void);
extern long vin(long,double,...);
long helper(long fixed,double anchor,...) {{
    va_list ap; va_start(ap,anchor);
    long ok=fixed==77 && anchor==9.25;
    for(long i=0;i<10;i++) {{
        long a=va_arg(ap,long); double b=va_arg(ap,double);
        if(a!=i+1 || b!=i+0.5)ok=0;
    }}
    va_end(ap); return ok?42:-1;
}}
int main(void){{return vout()==42 && vin(77L,9.25,{args})==42?0:1;}}
""")
PY
printf '1 helper\n' > "$tmp/elf.map"
printf '1 _helper\n' > "$tmp/macho.map"
compile=scripts/compile_state_ir_arm64.sh
for bad in bad_f32 bad_aftervar bad_param; do
    if bash "$compile" "$tmp/$bad.vsi" "$tmp/$bad.o" elf-object --symbols "$tmp/elf.map" 2>/dev/null; then
        echo "unexpected variadic acceptance: $bad" >&2; exit 1
    fi
done
for name in vout vin; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name" --symbols "$tmp/elf.map"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in vout vin; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name" --symbols "$tmp/macho.map"
    done
    clang -arch arm64 -O0 "$tmp/oracle.c" "$tmp/vout.o" "$tmp/vin.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then "$tmp/run"; echo 'PASS: native Darwin variadic unnamed scalar stack caller/callee'; fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-vout.o" "$tmp/elf-vin.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo 'PASS: emulated ELF variadic scalar register/stack caller/callee'
fi
echo 'PASS: target-specific promoted variadic scalar IR and malformed ordering rejected'
