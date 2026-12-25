#!/usr/bin/env python3
"""Prove optimizer keeps memory and calls ordered and invalidates call result."""
import platform
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path
from check_ir_differential import ROOT, record

DARWIN=platform.system()=="Darwin"
ARM=platform.machine() in ("arm64","aarch64")

def run(args, **kwargs):
    return subprocess.run(args,cwd=ROOT,check=True,**kwargs)

def main():
    with tempfile.TemporaryDirectory() as dirname:
        tmp=Path(dirname)
        obj,host=tmp/"host.o",tmp/"host"
        run(["nasm","-f","macho64" if DARWIN else "elf64",
             "compiler/state/arm64/compiler_host.asm","-o",str(obj)])
        run((["clang","-arch","x86_64"] if DARWIN else ["cc","-no-pie"])+[str(obj),"-o",str(host)])
        # x0 is a native callback, x1 is a pointer to caller memory.
        # The callback observes the pre-call store (999), replaces it with
        # folded argument 42, and returns 3. A successful optimized
        # call/read sequence returns 45 without stale constant propagation.
        records=[record(1),record(8,0,0),record(8,1,1),
                 record(2,2,40),record(2,3,2),record(3,2,2,3),
                 record(2,4,999),record(34,0,1,4,0),record(35,5,1,0,0),
                 record(9,0,1),record(9,1,2),record(10,2,0,2),
                 record(35,6,1,0,0),record(3,2,2,6),record(7,0,2)]
        data=struct.pack("<8sQQQ",b"VSI64IR1",len(records),7,1)+b"".join(records)
        code=run([str(host)],input=data,stdout=subprocess.PIPE).stdout
        assert code and len(code)%4==0
        words=struct.unpack("<"+"I"*(len(code)//4),code)
        assert 0xd63f0120 in words, "BLR removed"
        # Target base X9 (virtual address loaded by selector), store X10
        # and load X11. Extra dead load must be preserved, even if unused.
        assert words.count(0xf940012b)>=2
        assert 0xf900012a in words
        binary=tmp/"code.bin"; binary.write_bytes(code)
        symbol="_main" if DARWIN else "main"
        asm=tmp/"run.S"
        asm.write_text(f"""
.text
.p2align 2
.globl {symbol}
{symbol}:
 stp x29,x30,[sp,#-32]!
 mov x29,sp
 adr x0,callback
 add x1,sp,#16
 str xzr,[x1]
 bl generated
 cmp x0,#45
 b.ne bad
 ldr x0,[sp,#16]
 cmp x0,#42
 b.ne bad
 mov w0,#0
 b done
bad:
 mov w0,#1
done:
 ldp x29,x30,[sp],#32
 ret
callback:
 ldr x2,[x0]
 cmp x2,#999
 b.ne cb_bad
 str x1,[x0]
 mov x0,#3
 ret
cb_bad:
 mov x0,#0
 ret
.p2align 2
generated:
.incbin "{binary}"
""")
        exe=tmp/"run"
        if DARWIN and ARM:
            run(["clang","-arch","arm64",str(asm),"-o",str(exe)])
            run([str(exe)])
        elif not DARWIN and shutil.which("aarch64-linux-gnu-gcc") and shutil.which("qemu-aarch64"):
            run(["aarch64-linux-gnu-gcc","-static",str(asm),"-o",str(exe)])
            run(["qemu-aarch64",str(exe)])
        else:
            print("SKIP: generated effect-preserving function; ARM64 executor unavailable")
            return
        print("PASS: optimized native memory/callback sequence; folded arg, pre-call store, dead load, call result and post-call load")

if __name__=="__main__":
    main()
