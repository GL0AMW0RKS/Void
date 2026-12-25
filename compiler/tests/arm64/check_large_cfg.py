#!/usr/bin/env python3
"""Native CFG capacity/large successor-pair regression at 64/65/256 blocks."""
import platform
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path
from check_ir_differential import ROOT, record, mov64

DARWIN=platform.system()=="Darwin"
ARM=platform.machine() in ("arm64","aarch64")

def run(args,**kwargs):
    return subprocess.run(args,cwd=ROOT,check=True,**kwargs)

def serialize(records,blocks):
    return struct.pack("<8sQQQ",b"VSI64IR1",len(records),4,blocks)+b"".join(records)

def program(n):
    # All long cross-block live ranges begin at entry; final two high
    # successors form a real backward loop and exit. High odd/even IDs
    # exercise both slots, including 255, beyond any u64 bitmask.
    r=[record(1),record(2,0,0),record(2,1,1),record(2,2,3),record(5,0,1)]
    for block in range(1,n-3):
        r.extend((record(1,0,block),record(5,0,block+1)))
    r.extend((record(1,0,n-3),record(3,0,0,1),record(23,3,0,2),
              record(6,0,3,n-3,n-2),record(1,0,n-2),record(5,0,n-1),
              record(1,0,n-1),record(7,0,0)))
    return r

def folded_high_branch(n):
    r=[record(1),record(2,0,1),record(2,1,42),
       record(6,0,0,n-1,1)] # optimizer folds to large forward jump
    for block in range(1,n-1):
        r.extend((record(1,0,block),record(5,0,block+1)))
    r.extend((record(1,0,n-1),record(7,0,1)))
    return r

def main():
    with tempfile.TemporaryDirectory() as dirname:
        tmp=Path(dirname)
        host,obj=tmp/"host",tmp/"host.o"
        run(["nasm","-f","macho64" if DARWIN else "elf64",
             "compiler/state/arm64/compiler_host.asm","-o",str(obj)])
        run((["clang","-arch","x86_64"] if DARWIN else ["cc","-no-pie"])+[str(obj),"-o",str(host)])
        symbol="_main" if DARWIN else "main"
        asm=[".text",".p2align 2",f".globl {symbol}",f"{symbol}:",
             " stp x29,x30,[sp,#-16]!"]
        codes=[]
        for n in (64,65,97,256):
            data=serialize(program(n),n)
            code=run([str(host)],input=data,stdout=subprocess.PIPE).stdout
            assert code and len(code)%4==0
            path=tmp/f"code_{n}.bin";path.write_bytes(code)
            asm += [f" bl Lfunc{n}"," cmp x0,#3",f" b.ne Lbad{n}"]
            codes += [".p2align 2",f"Lfunc{n}:",f'.incbin "{path}"']
        for n in (65,256):
            code=run([str(host)],input=serialize(folded_high_branch(n),n),
                     stdout=subprocess.PIPE).stdout
            path=tmp/f"fold_{n}.bin";path.write_bytes(code)
            asm += [f" bl Lfold{n}"," cmp x0,#42",f" b.ne Lbadfold{n}"]
            codes += [".p2align 2",f"Lfold{n}:",f'.incbin "{path}"']
        asm += [" mov w0,#0"," b Ldone"]
        for i,n in enumerate((64,65,97,256)):
            asm += [f"Lbad{n}:",f" mov w0,#{i+1}"," b Ldone"]
        asm += ["Lbadfold65:"," mov w0,#5"," b Ldone",
                "Lbadfold256:"," mov w0,#6"," b Ldone",
                "Ldone:"," ldp x29,x30,[sp],#16"," ret"]
        # Reject unknown blocks, duplicates, missing IDs, entry backedges,
        # and oversized headers rather than truncate/wrap successor IDs.
        bad=[]
        records=program(256)
        r=records.copy();r[4]=record(5,0,256);bad.append(serialize(r,256))
        r=records.copy();r[-2]=record(1,0,254);bad.append(serialize(r,256))
        r=records.copy();r[-4]=record(1,0,255);bad.append(serialize(r,256))
        r=records.copy();r[-3]=record(5,0,0);bad.append(serialize(r,256))
        r=records.copy();r[-5]=record(6,0,3,253,0);bad.append(serialize(r,256))
        bad.append(serialize(records,257))
        for i,data in enumerate(bad):
            result=subprocess.run([str(host)],input=data,stdout=subprocess.PIPE)
            assert result.returncode!=0 and not result.stdout, i
        src=tmp/"run.S";src.write_text("\n".join(asm+codes)+"\n")
        exe=tmp/"run"
        if DARWIN and ARM:
            run(["clang","-arch","arm64",str(src),"-o",str(exe)])
            run([str(exe)])
        elif not DARWIN and shutil.which("aarch64-linux-gnu-gcc") and shutil.which("qemu-aarch64"):
            run(["aarch64-linux-gnu-gcc","-static",str(src),"-o",str(exe)])
            run(["qemu-aarch64",str(exe)])
        else:
            print("SKIP: generated large CFGs; ARM64 executor unavailable")
            return
        print("PASS: 64/65/97/256-block optimized native CFGs, high backward loops/folded high branches, malformed blocks/targets/entry-backedges rejected")
if __name__=="__main__":
    main()
