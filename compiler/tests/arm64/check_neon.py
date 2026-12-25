#!/usr/bin/env python3
"""Check the host encoder, then exercise the emitted NEON reduction on ARM64."""
import platform
import struct
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DARWIN = platform.system() == "Darwin"
ARM64 = platform.machine() in ("arm64", "aarch64")

def run(args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, **kwargs)

def elf_text(blob):
    """Read the .text section from an ELF64 assembler object."""
    assert blob[:6] == b"\x7fELF\x02\x01"
    shoff = struct.unpack_from("<Q", blob, 40)[0]
    entsize, count, stridx = struct.unpack_from("<HHH", blob, 58)
    def header(i):
        return struct.unpack_from("<IIQQQQIIQQ", blob, shoff + i * entsize)
    names = header(stridx)
    names = blob[names[4]:names[4] + names[5]]
    for i in range(count):
        h = header(i)
        if names[h[0]:].split(b"\0", 1)[0] == b".text":
            return blob[h[4]:h[4]+h[5]]
    raise AssertionError("Missing .text")


def check_static(tmp):
    out = tmp / "static.bin"
    run(["nasm", "-f", "bin", "compiler/tests/arm64/neon_static.asm",
         "-o", str(out)])
    actual = struct.unpack("<21I", out.read_bytes())
    expected = (
        0x4e238441,0x4e638441,0x4ea38441,0x4ee38441,
        0x6ee784bf,0x4eb39e51,0x4e231c41,0x4ea61ca4,
        0x6e291d07,0x4eecbd6a,0x3dffffe9,0x3d80056a,0x4e183ffe,
        0x6ea06c21,0x6ea06421,0x6eb1a821,0x6eb0a821,
        0x4f07e7e1,0x4f00e401,0x0e043c22,0x0e1c3c47)
    assert actual == expected, [(hex(a),hex(b)) for a,b in zip(actual,expected) if a!=b]
    print("PASS: 21 static NEON encodings")
    if shutil.which("clang"):
        ref = tmp / "reference.S"
        ref.write_text(""".text
add v1.16b,v2.16b,v3.16b
add v1.8h,v2.8h,v3.8h
add v1.4s,v2.4s,v3.4s
add v1.2d,v2.2d,v3.2d
sub v31.2d,v5.2d,v7.2d
mul v17.4s,v18.4s,v19.4s
and v1.16b,v2.16b,v3.16b
orr v4.16b,v5.16b,v6.16b
eor v7.16b,v8.16b,v9.16b
addp v10.2d,v11.2d,v12.2d
ldr q9,[sp,#65520]
str q10,[x11,#16]
umov x30,v31.d[1]
umin v1.4s,v1.4s,v0.4s
umax v1.4s,v1.4s,v0.4s
uminv s1,v1.4s
umaxv s1,v1.4s
movi v1.16b,#255
movi v1.16b,#0
umov w2,v1.s[0]
umov w7,v2.s[3]
""")
        obj = tmp / "reference.o"
        run(["clang","--target=aarch64-none-elf","-c",str(ref),"-o",str(obj)])
        assert elf_text(obj.read_bytes()) == out.read_bytes()
        print("PASS: static encodings match Clang AArch64 integrated assembler")


def main():
    if not DARWIN and ARM64:
        print("SKIP: NASM-generated x86-64 host emitter requires x86-64 or Rosetta")
        return
    qemu = not DARWIN and shutil.which("qemu-aarch64") and shutil.which("aarch64-linux-gnu-gcc")
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        check_static(tmp)
        obj = tmp / "host.o"
        generate = tmp / "generate"
        run(["nasm", "-f", "macho64" if DARWIN else "elf64",
             "compiler/tests/arm64/neon_host.asm", "-o", str(obj)])
        run((["clang", "-arch", "x86_64"] if DARWIN else ["cc", "-no-pie"]) +
            [str(obj), "-o", str(generate)])
        data = run([str(generate)], stdout=subprocess.PIPE).stdout
        words = struct.unpack("<20I", data)
        expected = (0x4eb184ff, 0x3dffffe9, 0x4e183ffe, 0x6e211c21, 0xf100083f, 0x540000e3,
                    0x3dc00000, 0x91004000, 0x4ee08421, 0xd1000821,
                    0xf100083f, 0x54ffff62, 0x4ee1bc21, 0x4e083c22,
                    0xf100003f, 0x54000060, 0xf9400003, 0x8b030042,
                    0xaa0203e0, 0xd65f03c0)
        assert words == expected, [(hex(a), hex(b)) for a,b in zip(words,expected) if a!=b]
        print("PASS: NEON dynamic encoding and atomic rejection")
        if (DARWIN and ARM64) or qemu:
            code = tmp / "code.bin"
            code.write_bytes(data[12:])
            asm = tmp / "native.S"
            symbol = "_neon_sum" if DARWIN else "neon_sum"
            asm.write_text(f'.text\n.p2align 2\n.globl {symbol}\n{symbol}:\n.incbin "{code}"\n'
                           + ('' if DARWIN else '.section .note.GNU-stack,"",%progbits\n'))
            c = tmp / "test.c"
            c.write_text(r'''
#include <stdint.h>
#include <stddef.h>
#include <assert.h>
#include <sys/mman.h>
#include <unistd.h>
#include <string.h>
extern uint64_t neon_sum(const uint64_t *, uint64_t);
int main(void) {
    uint64_t cells[129], sum=0;
    assert(neon_sum(NULL,0)==0);
    for (size_t i=0; i<129; ++i)
        cells[i]=UINT64_MAX-(i*73);
    for (size_t n=1;n<=129;++n) {
        sum+=cells[n-1];
        assert(neon_sum(cells,n)==sum);
    }
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
    char *region=mmap(0,page*2,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);
    assert(region != MAP_FAILED);
    assert(!mprotect(region+page,page,PROT_NONE));
    for (size_t n=1;n<12;++n) {
        uint64_t *at_end=(uint64_t *)(region+page)-n;
        memcpy(at_end,cells,n*sizeof(uint64_t));
        uint64_t scalar=0;
        for (size_t k=0;k<n;++k) scalar+=cells[k];
        assert(neon_sum(at_end,n)==scalar);
    }
    assert(!munmap(region,page*2));
    return 0;
}
''')
            binary = tmp / "native"
            cc = ["clang","-arch","arm64"] if DARWIN else ["aarch64-linux-gnu-gcc","-static"]
            run(cc + [str(asm),str(c),"-o",str(binary)])
            run(([] if DARWIN else ["qemu-aarch64"]) + [str(binary)])
            print("PASS: " + ("native" if DARWIN else "Linux QEMU") + " NEON sum, zero/odd/even/wrapping cases")
        else:
            print("SKIP: native ARM64 or cross-GCC with qemu-aarch64 required")

if __name__ == "__main__":
    main()
