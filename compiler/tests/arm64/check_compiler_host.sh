#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 - "$tmp" <<'PY'
from pathlib import Path
import struct, sys
p=Path(sys.argv[1])
rec=lambda op,dst=0,a=0,b=0,c=0: struct.pack('<IIQQQ',op,dst,a,b,c)
r=[rec(1),rec(2,0,19),rec(2,1,23),rec(3,2,0,1),rec(7,0,2)]
header=struct.pack('<8sQQQ',b'VSI64IR1',len(r),3,1)
(p/'good').write_bytes(header+b''.join(r))
(p/'bad').write_bytes(header+b''.join(r)+b'x')
PY
bash scripts/compile_state_ir_arm64.sh "$tmp/good" "$tmp/raw" raw
if bash scripts/compile_state_ir_arm64.sh "$tmp/bad" "$tmp/invalid" raw; then exit 1; fi
[[ ! -e "$tmp/invalid" ]]
bash scripts/compile_state_ir_arm64.sh "$tmp/good" "$tmp/elf.o" elf-object --symbol main
file "$tmp/elf.o" | grep -q 'ARM aarch64'
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
 bash scripts/compile_state_ir_arm64.sh "$tmp/good" "$tmp/native" macho-executable --symbol _main
 rc=0; "$tmp/native" || rc=$?
 [[ $rc == 42 ]]
 echo 'PASS: serialized state IR -> optimizer -> machine code -> native Mach-O executable'
fi
echo 'PASS: checked IR entry point and ELF object output'
