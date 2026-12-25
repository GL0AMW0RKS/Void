#!/usr/bin/env python3
"""New scalar IR ops vs independent u64 oracle, folded and runtime inputs."""
import platform
import random
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

from check_ir_differential import ROOT, MASK, record, mov64

DARWIN = platform.system() == "Darwin"
ARM = platform.machine() in ("arm64", "aarch64")
RNG = random.Random(0x5343414C4152)
MUL, AND, OR, XOR, EQ, ULT, U32 = range(18, 25)
OPERATIONS = {
    MUL: lambda a, b: a * b & MASK,
    AND: lambda a, b: a & b,
    OR: lambda a, b: a | b,
    XOR: lambda a, b: a ^ b,
    EQ: lambda a, b: int(a == b),
    ULT: lambda a, b: int(a < b),
    U32: lambda a, b: a & 0xffffffff,
}

def run(args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, **kwargs)

def package(records, regs):
    return struct.pack("<8sQQQ", b"VSI64IR1", len(records), regs, 1) + b"".join(records)

def program(op, a, b, runtime):
    records = [record(1), record(8, 0, 0) if runtime else record(2, 0, a)]
    if op != U32:
        records.append(record(8, 1, 1) if runtime else record(2, 1, b))
    # Destination aliases an input; register allocator must preserve read order.
    records.extend((record(op, 0, 0, 0 if op == U32 else 1),
                    record(7, 0, 0)))
    return package(records, 1 if op == U32 else 2)

def main():
    with tempfile.TemporaryDirectory() as dirname:
        tmp = Path(dirname)
        obj, host = tmp / "host.o", tmp / "host"
        run(["nasm", "-f", "macho64" if DARWIN else "elf64",
             "compiler/state/arm64/compiler_host.asm", "-o",str(obj)])
        run((["clang","-arch","x86_64"] if DARWIN else ["cc","-no-pie"]) +
            [str(obj),"-o",str(host)])
        vectors = [(0,0),(1,2),(MASK,MASK),(MASK,1),(0,MASK),
                   (1<<63,2),(0xf0,0x5a),(0xffffffff89abcdef,0),
                   (1<<32,0)]
        vectors.extend((RNG.getrandbits(64), RNG.getrandbits(64)) for _ in range(8))
        symbol = "_main" if DARWIN else "main"
        asm = [".text",".p2align 2",f".globl {symbol}",f"{symbol}:",
               " stp x29,x30,[sp,#-16]!"," mov x29,sp"]
        codes = []
        i = 0
        for op, oracle in OPERATIONS.items():
            for a,b in vectors:
                for runtime in (False,True):
                    result = run([str(host)],input=program(op,a,b,runtime),stdout=subprocess.PIPE)
                    code = result.stdout
                    assert code and len(code)%4==0
                    path = tmp/f"code{i}.bin"
                    path.write_bytes(code)
                    codes.extend((".p2align 2",f"Lfunc{i}:",f'.incbin "{path}"'))
                    asm.extend(mov64("x0",a)+mov64("x1",b))
                    asm.append(f" bl Lfunc{i}")
                    asm.extend(mov64("x9",oracle(a,b)))
                    asm.extend((" cmp x0,x9",f" b.eq Lpass{i}",
                                f" mov w0,#{i+1}", " b Ldone", f"Lpass{i}:"))
                    i+=1
        # New reserved fields and operands must be checked by the actual driver.
        for bad in (record(U32,0,0,1,0), record(U32,0,0,0,1),
                    record(MUL,0,0,0,1), record(MUL,0,0,1),
                    record(U32,0,1,0,0), record(EQ,1,0,0)):
            result=subprocess.run([str(host)],input=package(
                [record(1),record(2,0,1),bad,record(7,0,0)],1),
                stdout=subprocess.PIPE)
            assert result.returncode!=0 and not result.stdout
        asm.extend((" mov w0,#0","Ldone:"," ldp x29,x30,[sp],#16"," ret"))
        source=tmp/"scalar.S"
        source.write_text("\n".join(asm+codes)+"\n")
        exe=tmp/"scalar"
        if DARWIN and ARM:
            run(["clang","-arch","arm64",str(source),"-o",str(exe)])
            run([str(exe)])
        elif not DARWIN and shutil.which("aarch64-linux-gnu-gcc") and shutil.which("qemu-aarch64"):
            run(["aarch64-linux-gnu-gcc","-static",str(source),"-o",str(exe)])
            run(["qemu-aarch64",str(exe)])
        else:
            print(f"SKIP: compiled {i} cases, ARM64 executor unavailable")
            return
        print(f"PASS: {i} native scalar IR results (folded and runtime inputs) plus invalid operand rejection")

if __name__=="__main__":
    main()
