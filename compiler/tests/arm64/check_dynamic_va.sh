#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -B - "$tmp" <<'PY'
import pathlib,struct,sys
p=pathlib.Path(sys.argv[1])
def write(name,r,nreg,blocks=1):
    (p/(name+'.vsi')).write_bytes(b'VSI64IR1'+struct.pack('<QQQ',len(r),nreg,blocks)+b''.join(struct.pack('<IIQQQ',*x) for x in r))
def make(name,params):
    r=[(1,0,0,0,0)]+[(40,i,bank,0,0) for i,bank in enumerate(params)]
    c=len(params); sm=c+1; i=c+2; one=c+3; cond=c+4; gp=c+5; fp=c+6
    r +=[(45,c,0,0,0),(2,sm,0,0,0),(2,i,0,0,0),(2,one,1,0,0),(5,0,1,0,0),
         (1,0,1,0,0),(23,cond,i,0,0),(6,0,cond,2,3),
         (1,0,2,0,0),(46,gp,c,0,0),(46,fp,c,1,0),
         (3,sm,sm,gp,0),(3,sm,sm,fp,0),(3,i,i,one,0),(5,0,1,0,0),
         (1,0,3,0,0),(47,0,c,0,0),(7,0,sm,0,0)]
    write(name,r,c+7,4)
make('dynamic',[0])
make('named_stack',[0]*9+[1]*9)
write('bad_duplicate',[(1,0,0,0,0),(45,0,0,0,0),(45,1,0,0,0),(7,0,1,0,0)],2)
write('bad_missing',[(1,0,0,0,0),(40,0,0,0,0),(46,1,0,0,0),(7,0,1,0,0)],2)
write('bad_static',[(1,0,0,0,0),(44,0,0,0,0),(45,1,0,0,0),(7,0,1,0,0)],2)
write('bad_explicit',[(1,0,0,0,0),(8,0,0,0,0),(45,1,0,0,0),(7,0,1,0,0)],2)
write('bad_bank',[(1,0,0,0,0),(45,0,0,0,0),(46,1,0,2,0),(7,0,1,0,0)],2)
args=', '.join(f'{i+1}L,{i+0.5}' for i in range(12))
(p/'oracle.c').write_text(f"""
#include <stdint.h>
#include <string.h>
extern uint64_t dynamic(long count,...);
extern uint64_t named_stack(long,long,long,long,long,long,long,long,long,
    double,double,double,double,double,double,double,double,double,...);
static uint64_t expect(int n){{
 uint64_t total=0; for(int i=0;i<n;i++){{uint64_t u;double d=i+0.5;memcpy(&u,&d,8);total+=u+i+1;}}return total;
}}
int main(void){{
 if(dynamic(0)!=0||dynamic(1,1L,0.5)!=expect(1)||dynamic(12,{args})!=expect(12))return 1;
 if(named_stack(12,1,2,3,4,5,6,7,8,0.25,1.25,2.25,3.25,4.25,5.25,6.25,7.25,8.25,{args})!=expect(12))return 2;
 return dynamic(1,1L,0.5)!=expect(1);
}}
""")
PY
compile=scripts/compile_state_ir_arm64.sh
for bad in bad_duplicate bad_missing bad_static bad_explicit bad_bank; do
    if bash "$compile" "$tmp/$bad.vsi" "$tmp/$bad.o" elf-object 2>/dev/null; then
        echo "unexpected dynamic variadic acceptance: $bad" >&2; exit 1
    fi
done
for name in dynamic named_stack; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in dynamic named_stack; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name"
    done
    clang -arch arm64 -O0 "$tmp/oracle.c" "$tmp/dynamic.o" "$tmp/named_stack.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then "$tmp/run"; echo 'PASS: native Darwin dynamic variadic loops and named stack overflow'; fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-dynamic.o" "$tmp/elf-named_stack.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo 'PASS: emulated ELF dynamic variadic register-save and stack cursor'
fi
echo 'PASS: dynamic variadic ELF object generation and malformed IR rejection'
