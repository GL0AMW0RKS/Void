#!/usr/bin/env python3
"""Compare native State source execution to the established x86-64 compiler."""
import os
import platform
import random
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
RNG = random.Random(0x5A7E64)
DARWIN = platform.system() == "Darwin" and platform.machine() == "arm64"
QEMU = (platform.system() == "Linux" and platform.machine() == "x86_64"
        and shutil.which("aarch64-linux-gnu-gcc") and shutil.which("qemu-aarch64"))
ENV = dict(os.environ, VOID_NATIVE_ARM64_STATE="1", VOID_EXPERIMENTAL_ARM64_STATE="0", VOID_STATE_MACHINE_IR="1")


def run(args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, timeout=120, **kwargs)


def source(case):
    n = RNG.randrange(3, 64)
    groups = 1 if case % 3 == 0 else RNG.randrange(2, 8)
    steps = RNG.randrange(0, 8)
    score = f"(i * {RNG.getrandbits(32)}) + {RNG.getrandbits(32)}" if case % 2 else "rand()"
    delta = f"(i * {RNG.randrange(0, 5)}) + {RNG.randrange(0, 5)}" if case % 2 else "rand()"
    lines = [
        "state rows(g,id,score,delta)",
        f"query lo = min(score) by g[{groups}] tie id",
        f"query hi = max(score) by g[{groups}] tie id",
        f"seed {RNG.getrandbits(32)}",
        f"for i in 0..{n} {{ put rows[i] = (i % {groups},i,{score},{delta}) }}",
        f"for step in 0..{steps} {{ each rows.score += delta }}",
        f"for group in 0..{groups} {{ print(lo(group)) print(hi(group)) }}",
        f"for i in 0..{n} {{ rows[i].score = rand() }}",
    ]
    for index in RNG.sample(range(n), RNG.randrange(0, n // 2 + 1)):
        lines.append(f"delete rows[{index}]")
    lines += [
        f"for step in 0..{steps} {{ each rows.score += score print(lo(step % {groups})) }}",
        f"for group in 0..{groups} {{ print(lo(group)) print(hi(group)) }}",
        "dump rows",
    ]
    return "\n".join(lines) + "\n"


def main():
    if not DARWIN and not QEMU:
        print("SKIP: randomized ARM64 State requires native Mac or Linux QEMU cross tools")
        return
    with tempfile.TemporaryDirectory() as folder:
        p = Path(folder)
        for case in range(32):
            src, x86, arm, obj = (p / name for name in ("case.void", "x86", "arm", "arm.o"))
            src.write_text(source(case))
            run(["scripts/voidc", "build", "--arch=x86_64", str(src), "-o", str(x86)],
                stdout=subprocess.DEVNULL)
            if DARWIN:
                run(["scripts/voidc", "build", "--arch=arm64", str(src), "-o", str(arm)],
                    env=ENV, stdout=subprocess.DEVNULL)
                target = [str(arm)]
            else:
                run(["scripts/voidc", "build", "--target=linux", "--arch=arm64", "--emit=object",
                     str(src), "-o", str(obj)], env=ENV, stdout=subprocess.DEVNULL)
                # Object ABI exports independent run/feed functions, not main.
                harness = p / "main.S"
                harness.write_text(".text\n.global main\nmain:\nmov w0,#1\nb void_run_rows\n")
                run(["aarch64-linux-gnu-gcc", "-static", str(harness), str(obj), "-o", str(arm)])
                target = ["qemu-aarch64", str(arm)]
            expected = run([str(x86)], stdout=subprocess.PIPE).stdout
            actual = run(target, stdout=subprocess.PIPE).stdout
            assert expected == actual, f"State source differential mismatch case {case}:\n{src.read_text()}"
        print("PASS: 32 seeded randomized State source programs, native ARM64 vs x86-64")


if __name__ == "__main__":
    main()
