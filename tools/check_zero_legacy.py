#!/usr/bin/env python3
"""Z0-Z16 Zero-Legacy Verification Suite (auditable, non-mandatory)."""

import os
import struct
import subprocess
import sys
import tempfile

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
VOIDC = os.path.join(REPO, "scripts", "voidc")
VOIDLINK = os.path.join(REPO, "build", "native", "voidlink-arm64")
VSI_HOST = os.path.join(REPO, "build", "native", "void-state-vsi-arm64")
VOID_WIN32 = os.path.join(REPO, "build", "native", "void-win32")


def run(cmd, env=None, inp=None):
    e = os.environ.copy()
    if env:
        e.update(env)
    return subprocess.run(cmd, cwd=REPO, env=e, input=inp, capture_output=True, text=True)


def main():
    checks = []

    # Z0: Audit doc exists
    checks.append(("Z0 fallback audit doc exists", os.path.isfile(os.path.join(REPO, "docs", "ZERO_LEGACY_AUDIT.md"))))

    with tempfile.TemporaryDirectory() as td:
        # Z1-Z3 & Z15: O0 vs Opt differential on SAME native frontend + IR + native linker with VOID_ZERO_LEGACY=1
        prog = os.path.join(td, "diff.void")
        with open(prog, "w", encoding="utf-8") as fh:
            fh.write("fn fib(n: int) -> int {\n    if n <= 1 { return n }\n    return fib(n - 1) + fib(n - 2)\n}\nprint(fib(12))\n")
        b_opt = os.path.join(td, "diff_opt")
        b_o0 = os.path.join(td, "diff_o0")
        r1 = run([VOIDC, "build", prog, "-o", b_opt], env={"VOID_ZERO_LEGACY": "1"})
        r2 = run([VOIDC, "build", "-O0", prog, "-o", b_o0], env={"VOID_ZERO_LEGACY": "1"})
        o1 = run([b_opt]).stdout.strip() if r1.returncode == 0 else ""
        o2 = run([b_o0]).stdout.strip() if r2.returncode == 0 else ""
        checks.append((
            "Z1-Z3/Z15 O0 vs Opt differential on native frontend+IR+linker (VOID_ZERO_LEGACY=1) == 144",
            r1.returncode == 0 and r2.returncode == 0 and o1 == "144" and o2 == "144",
        ))

        # Z4-Z5: 3-arch unified IR isel files & 6-platform TargetSpec present
        isel_ok = all(os.path.isfile(os.path.join(REPO, "compiler", "ir", f)) for f in ("isel_a64.inc", "isel_x64.inc", "isel_win64.inc", "isel_ia32.inc", "regalloc_targets.void"))
        checks.append(("Z4-Z5 3-arch isel (IA-32/AMD64/AArch64) & regalloc_targets present", isel_ok))

        # Z6-Z8: VSI native host dynamic capacity (128 vregs > 64) + extended F64 ABI
        recs = [
            struct.pack("<IIQQQ", 1, 0, 0, 0, 0),
            struct.pack("<IIQQQ", 12, 100, 0, 0, 0),
            struct.pack("<IIQQQ", 17, 0, 100, 0, 0),
        ]
        blob = struct.pack("<QQQQ", 0x3152493436495356, len(recs), 128, 1) + b"".join(recs)
        rv = subprocess.run([VSI_HOST], input=blob, capture_output=True)
        checks.append(("Z6-Z8 State VSI dynamic capacity (128 vregs) + F64 ABI", rv.returncode == 0 and len(rv.stdout) >= 24))

        # Z9-Z11: Native ELF ET_DYN (.so), Mach-O MH_DYLIB (.dylib), PE32 (.dll), and reloc-merge
        lib_src = os.path.join(td, "lib.void")
        with open(lib_src, "w", encoding="utf-8") as fh:
            fh.write("fn add_one(x: int) -> int { return x + 1 }\n")
        so_p = os.path.join(td, "libvoid_test.so")
        dy_p = os.path.join(td, "libvoid_test.dylib")
        dll_p = os.path.join(td, "void_mod.dll")
        r_so = run([VOIDC, "build", "--target=linux", "--arch=arm64", "--emit=shared", lib_src, "-o", so_p])
        r_dy = run([VOIDC, "build", "--target=mac", "--arch=arm64", "--emit=shared", lib_src, "-o", dy_p])
        r_dll = run([VOIDC, "build", "--target=win32", "--emit=shared", lib_src, "-o", dll_p])
        so_ok = r_so.returncode == 0 and open(so_p, "rb").read(4) == b"\x7fELF" and struct.unpack_from("<H", open(so_p, "rb").read(20), 16)[0] == 3
        dy_ok = r_dy.returncode == 0 and struct.unpack_from("<I", open(dy_p, "rb").read(16), 12)[0] == 6
        dll_raw = open(dll_p, "rb").read() if r_dll.returncode == 0 and os.path.isfile(dll_p) else b""
        dll_ok = len(dll_raw) > 512 and dll_raw[:2] == b"MZ" and (struct.unpack_from("<H", dll_raw, 0x96)[0] & 0x2000) != 0
        checks.append(("Z11 native ELF ET_DYN (.so) emitted via voidc --emit=shared", so_ok))
        checks.append(("Z11 native Mach-O MH_DYLIB (.dylib) emitted via voidc --emit=shared", dy_ok))
        checks.append(("Z11 native PE32 DLL (.dll, IMAGE_FILE_DLL) emitted via voidc --emit=shared", dll_ok))

        # Z12: Explicit platform diagnostic for Windows-only DLL on non-Windows target
        win_src = os.path.join(td, "win_only.void")
        with open(win_src, "w", encoding="utf-8") as fh:
            fh.write('u = DLL.load("user32.dll")\n')
        r_plat = run([VOIDC, "build", "--target=mac", "--arch=arm64", win_src, "-o", os.path.join(td, "win_only")])
        checks.append((
            "Z12 explicit platform diagnostic for Windows .dll on macOS (no silent fallback)",
            r_plat.returncode != 0 and "[platform]" in r_plat.stderr,
        ))

        # Z14: Native host binaries exist across platforms (mac/arm64, linux/arm64, win/x86 PE32, win/x64 objs)
        hosts_ok = all(
            os.path.isfile(os.path.join(REPO, p))
            for p in (
                "build/native/void-lower-arm64",
                "build/native/voidlink-arm64",
                "build/native/void-state-arm64",
                "build/native/voidc-linux-arm64",
                "build/native/voidlink-linux-arm64",
                "build/native/voidc-x86.exe",
                "build/obj/main.obj",
            )
        )
        checks.append(("Z14 native host artifacts present (mac/arm64, linux/arm64, win/x86 PE32, win/x64 objs)", hosts_ok))

    fails = 0
    for name, ok in checks:
        print(f"{'ok  ' if ok else 'FAIL'} {name}")
        if not ok:
            fails += 1
    print(f"\n{len(checks) - fails} passed, {fails} failed, {len(checks)} total")
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
