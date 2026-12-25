#!/usr/bin/env python3
"""Exercise generated reduction kernels via the production NASM host entry point."""
import platform
import random
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
KINDS = ("sum-u64", "min-u32", "max-u32")

def run(args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, **kwargs)

def emit(kind, output, fmt):
    run(["bash", "scripts/compile_neon_reduction_arm64.sh", kind, str(output), fmt])

def elf_execute(raw, cells, kind, tmp):
    from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_INTR
    from unicorn.arm64_const import UC_ARM64_REG_X0, UC_ARM64_REG_X8
    delta = 20 + len(raw)
    adr = 0x10000000 | ((delta & 3) << 29) | ((delta >> 2) << 5)
    stub = struct.pack("<5I", adr, 0xd2800001 | (len(cells) << 5),
                       0x94000003, 0xd2800ba8, 0xd4000001)
    width = "Q" if kind == "sum-u64" else "I"
    src, image = tmp / "entry.bin", tmp / "entry.elf"
    src.write_bytes(stub + raw + struct.pack("<" + width * len(cells), *cells))
    run(["bash", "scripts/package_arm64_code.sh", str(src), str(image), "elf-executable"])
    data = image.read_bytes()
    assert data[:7] == b"\x7fELF\x02\x01\x01"
    etype, machine, ver, entry, phoff = struct.unpack_from("<HHIQQ", data, 16)
    assert (etype, machine, ver) == (2, 183, 1)
    psize, pcount = struct.unpack_from("<HH", data, 54)
    assert psize == 56
    uc = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    for i in range(pcount):
        ptype, flags, offset, va, _, filesz, memsz, align = struct.unpack_from(
            "<IIQQQQQQ", data, phoff+i*psize)
        if ptype != 1:
            continue
        lo = va & ~4095
        uc.mem_map(lo, ((va+memsz+4095)&~4095)-lo)
        uc.mem_write(va, data[offset:offset+filesz])
        assert (flags & 1) and va <= entry < va + filesz
    exits = []
    def hook(emu, interrupt, _):
        assert emu.reg_read(UC_ARM64_REG_X8) == 93
        exits.append(emu.reg_read(UC_ARM64_REG_X0))
        emu.emu_stop()
    uc.hook_add(UC_HOOK_INTR, hook)
    uc.emu_start(entry, entry+len(src.read_bytes()), count=10000)
    expected = (sum(cells) & ((1<<64)-1)) if kind=="sum-u64" else (
        min(cells, default=(1<<32)-1) if kind=="min-u32" else max(cells, default=0))
    assert exits == [expected], (kind,cells,exits,expected)

def main():
    host=platform.machine()
    darwin=platform.system()=="Darwin"
    if host not in ("x86_64","amd64") and not (darwin and host=="arm64"):
        print("SKIP: x86-64 emitter host or Apple Silicon Rosetta required")
        return
    with tempfile.TemporaryDirectory() as d:
        tmp=Path(d)
        generated={}
        for kind in KINDS:
            out=tmp / (kind+".bin")
            emit(kind,out,"raw")
            generated[kind]=out.read_bytes()
            assert len(generated[kind])==(68 if kind=="sum-u64" else 84)
            obj=tmp / (kind+".o")
            emit(kind,obj,"elf-object")
            assert obj.read_bytes()[:7]==b"\x7fELF\x02\x01\x01"
        print("PASS: standalone reduction compiler emits raw and AArch64 ELF objects")
        rng=random.Random(0x53D4)
        try:
            import unicorn
        except ImportError:
            print("SKIP: Unicorn not installed; packaged ELF execution not verified")
        else:
            for kind, raw in generated.items():
                bits=64 if kind=="sum-u64" else 32
                cases=[[],[0],[(1<<bits)-1],[0,(1<<bits)-1,123,0,7]]
                cases.append([rng.getrandbits(bits) for _ in range(129)])
                for cells in cases: elf_execute(raw,cells,kind,tmp)
            print("PASS: 15 packaged ELF reduction executions with emulated Linux exit syscall")
        if darwin and host=="arm64":
            objects=[]
            for kind in KINDS:
                obj=tmp / (kind+"-macho.o")
                emit(kind,obj,"macho-object")
                objects.append(str(obj))
            run(["clang","-arch","arm64","-O2","compiler/tests/arm64/check_neon_reductions.c",
                 *objects,"-o",str(tmp/"native")])
            run([str(tmp/"native")])
        elif not darwin and shutil.which("aarch64-linux-gnu-gcc") and shutil.which("qemu-aarch64"):
            objects=[str(tmp / (kind+".o")) for kind in KINDS]
            run(["aarch64-linux-gnu-gcc","-static","-O2",
                 "compiler/tests/arm64/check_neon_reductions.c",*objects,
                 "-o",str(tmp/"linux")])
            run(["qemu-aarch64",str(tmp/"linux")])
            print("PASS: generated AArch64 ELF reductions linked with cross-GCC and executed under Linux QEMU")
        else:
            print("SKIP: native Apple Silicon or cross-GCC with qemu-aarch64 unavailable")
if __name__=="__main__":
    main()
