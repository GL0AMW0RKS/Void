#!/usr/bin/env python3
"""Differential check: native emitted ARM64 vs independent wrapping IR oracle."""
import platform
import random
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
MASK = (1 << 64) - 1
rng = random.Random(0x564F4944)
DARWIN = platform.system() == "Darwin"
ARM = platform.machine() in ("arm64", "aarch64")


def run(args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, **kwargs)


def record(op, dst=0, a=0, b=0, c=0):
    return struct.pack("<IIQQQ", op, dst, a, b, c)


def program(use_params, branch):
    args = [rng.getrandbits(64) for _ in range(2)]
    data = [record(1)]
    values = []
    if use_params:
        for i in range(2):
            data.append(record(8, i, i))
            values.append(args[i])
    # Pressure: constants are live simultaneously until consumed.
    while len(values) < 24:
        n = rng.getrandbits(64)
        data.append(record(2, len(values), n))
        values.append(n)
    for _ in range(48):
        l, r = rng.randrange(len(values)), rng.randrange(len(values))
        dst = rng.randrange(len(values))
        op = rng.choice((3, 4))
        data.append(record(op, dst, l, r))
        values[dst] = ((values[l] + values[r]) if op == 3 else
                       (values[l] - values[r])) & MASK
    one, two = rng.sample(range(len(values)), 2)
    if branch:
        condition = rng.randrange(len(values))
        data.append(record(6, 0, condition, 1, 2))
        data.extend((record(1, 0, 1), record(7, 0, one),
                     record(1, 0, 2), record(7, 0, two)))
        expected = values[one if values[condition] else two]
        blocks = 3
    else:
        data.append(record(7, 0, one))
        expected = values[one]
        blocks = 1
    return struct.pack("<8sQQQ", b"VSI64IR1", len(data), len(values), blocks) + b"".join(data), args, expected


def mov64(reg, value):
    lines = [f" movz {reg}, #{value & 65535}"]
    for shift in (16, 32, 48):
        lines.append(f" movk {reg}, #{(value >> shift) & 65535}, lsl #{shift}")
    return lines


def main():
    with tempfile.TemporaryDirectory() as dirname:
        tmp = Path(dirname)
        host = tmp / "host"
        obj = tmp / "host.o"
        run(["nasm", "-f", "macho64" if DARWIN else "elf64",
             "compiler/state/arm64/compiler_host.asm", "-o", str(obj)])
        run((["clang", "-arch", "x86_64"] if DARWIN else ["cc", "-no-pie"])
            + [str(obj), "-o", str(host)])
        symbol = "_main" if DARWIN else "main"
        asm = [".text", ".p2align 2", f".globl {symbol}", f"{symbol}:",
               " stp x29,x30,[sp,#-16]!", " mov x29,sp"]
        codes = []
        for i in range(96):
            ir, args, expect = program(i % 2 == 1, i % 3 == 0)
            result = subprocess.run([str(host)], input=ir, stdout=subprocess.PIPE)
            assert result.returncode == 0, f"IR rejected: case {i}"
            code = result.stdout
            assert code and len(code) % 4 == 0
            path = tmp / f"code_{i}.bin"
            path.write_bytes(code)
            codes.extend((".p2align 2", f"Lfunc{i}:", f'.incbin "{path}"'))
            asm.extend(mov64("x0", args[0]) + mov64("x1", args[1]))
            asm.append(f" bl Lfunc{i}")
            asm.extend(mov64("x9", expect))
            asm.extend((" cmp x0,x9", f" b.eq Lpass{i}", f" mov w0,#{i+1}",
                        " b Ldone", f"Lpass{i}:"))
        asm += [" mov w0,#0", "Ldone:", " ldp x29,x30,[sp],#16", " ret"] + codes
        source = tmp / "cases.S"
        source.write_text("\n".join(asm) + "\n")
        exe = tmp / "cases"
        if DARWIN and ARM:
            run(["clang", "-arch", "arm64", str(source), "-o", str(exe)])
            run([str(exe)])
        elif not DARWIN and shutil.which("aarch64-linux-gnu-gcc") and shutil.which("qemu-aarch64"):
            run(["aarch64-linux-gnu-gcc", "-static", str(source), "-o", str(exe)])
            run(["qemu-aarch64", str(exe)])
        else:
            print("SKIP: generated 96 valid programs; ARM64 executor unavailable")
            return
        print("PASS: 96 randomized optimized/unoptimized IR programs vs independent u64 oracle")


if __name__ == "__main__":
    main()
