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
tests=[]
for name,n,bank,param,shape,symbol in [('d3',3,1,12,7,1),('d4',4,1,12,8,2),('s3',3,2,25,9,3),('s4',4,2,25,10,4)]:
    r=[(1,0,0,0,0)]+[(param,i,i,0,0) for i in range(n)]
    r += [(28,i,i,bank,i) for i in range(n)]
    r += [(16,n,symbol,n,shape)]
    r += [(29,n+i,i,bank,0) for i in range(1,n)]
    r += [(36,0,n+i,bank,i) for i in range(n)]+[(37,0,n,bank,0)]
    write(name,r,2*n)
    if name=='d4':
        bad=r.copy();bad[-2]=(36,0,7,1,2);write('bad-return-lane',bad,2*n)
        bad=r.copy();bad[11]=(29,6,3,1,0);write('bad-result-lane',bad,2*n)
    typ='double' if bank==1 else 'float'
    fields=','.join('m%d'%i for i in range(n)); init=','.join(str(i+1.25) for i in range(n))
    updates=','.join(f'x.m{i}+{i+0.5}' for i in range(n))
    pred=' && '.join(f'{name}_out.m{i}=={2*i+1.75}' for i in range(n))
    tests.append((f'typedef struct {{{typ} {fields};}} T_{name};\nextern T_{name} {name}(T_{name});\nT_{name} helper_{name}(T_{name} x){{return (T_{name}){{{updates}}};}}',
                  f'T_{name} {name}_out={name}((T_{name}){{{init}}});',pred))
(p/'oracle.c').write_text('\n'.join(x[0] for x in tests)+'\nint main(void){\n'+'\n'.join(x[1] for x in tests)+'\nreturn !('+' && '.join(x[2] for x in tests)+');\n}')
PY
printf '1 helper_d3\n2 helper_d4\n3 helper_s3\n4 helper_s4\n' > "$tmp/elf.map"
printf '1 _helper_d3\n2 _helper_d4\n3 _helper_s3\n4 _helper_s4\n' > "$tmp/macho.map"
compile=scripts/compile_state_ir_arm64.sh
for bad in bad-return-lane bad-result-lane; do
    if bash "$compile" "$tmp/$bad.vsi" "$tmp/$bad.o" elf-object --symbols "$tmp/elf.map" 2>/dev/null; then
        echo "unexpected invalid HFA acceptance: $bad" >&2; exit 1
    fi
done
for name in d3 d4 s3 s4; do
    bash "$compile" "$tmp/$name.vsi" "$tmp/elf-$name.o" elf-object --symbol "$name" --symbols "$tmp/elf.map"
done
if [[ $(uname -s) == Darwin ]]; then
    for name in d3 d4 s3 s4; do
        bash "$compile" "$tmp/$name.vsi" "$tmp/$name.o" macho-object --symbol "_$name" --symbols "$tmp/macho.map"
    done
    clang -arch arm64 "$tmp/oracle.c" "$tmp/d3.o" "$tmp/d4.o" "$tmp/s3.o" "$tmp/s4.o" -o "$tmp/run"
    if [[ $(uname -m) == arm64 ]]; then
        "$tmp/run"
        echo "PASS: native three/four-member HFA F32/F64 argument and return lanes"
    fi
elif command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    aarch64-linux-gnu-gcc -static -no-pie "$tmp/oracle.c" "$tmp/elf-d3.o" "$tmp/elf-d4.o" "$tmp/elf-s3.o" "$tmp/elf-s4.o" -o "$tmp/run"
    qemu-aarch64 "$tmp/run"
    echo "PASS: emulated three/four-member HFA"
fi
echo "PASS: HFA object generation and malformed lane rejection"
