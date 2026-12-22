#!/usr/bin/env python3
"""End-to-end test of pure-Void voidas + voidlink with ZERO nasm, ZERO link.exe, and ZERO Python assembler!

Compiles tools/voidas/voidas_main.void using the hand-written x86-64 Void compiler,
runs the compiled native Void assembler on 4 x86-64 modules to emit real Win64 COFF .obj
binaries, links them into a PE32+ executable, and runs the executable in Unicorn to verify
stdout ('sum=142\\n') & exit code 0.
"""

import os
import struct
import subprocess
import sys
import tempfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools", "emu"))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools", "voidlink"))

import run_tests as rt  # noqa: E402
import check_multi_link as cml  # noqa: E402


def compile_native_voidas(nasm="nasm"):
    """Build the flat Void compiler image and compile voidas_main.void."""
    build = subprocess.run(
        [sys.executable, os.path.join(REPO_ROOT, "tools", "emu", "build_flat.py"), "--nasm", nasm],
        capture_output=True, text=True,
    )
    assert build.returncode == 0, f"build_flat failed: {build.stdout}\n{build.stderr}"
    entry = int(open(os.path.join(rt.WORK_DIR, "entry.txt"), "r", encoding="utf-8").read().strip() or "0")
    src = open(os.path.join(REPO_ROOT, "tools", "voidas", "voidas_main.void"), "rb").read()
    manifest, st = rt.run_compiler(src, entry, REPO_ROOT)
    assert manifest is not None and st["exit"] == 0, f"compiling voidas_main.void failed: {st}"
    return manifest


def assemble_with_native_voidas(manifest, asm_src, out_obj_path):
    vfs = {"/in.asm": asm_src.encode("utf-8")}
    _out, exit_code = rt.run_generated(manifest, vfs=vfs)
    assert exit_code == 0 and "/out.obj" in vfs, f"native voidas failed (exit={exit_code})"
    obj_bytes = vfs["/out.obj"]
    with open(out_obj_path, "wb") as fh:
        fh.write(obj_bytes)
    machine, nsec = struct.unpack_from("<HH", obj_bytes, 0)
    nsym, = struct.unpack_from("<I", obj_bytes, 12)
    assert machine == 0x8664, f"bad COFF machine: {machine:#x}"
    return len(obj_bytes), nsec, nsym


def main():
    checks = []
    manifest = compile_native_voidas(os.environ.get("NASM", "nasm"))
    with tempfile.TemporaryDirectory() as tmp:
        objs = []
        for label, src in [
            ("a", cml.OBJ_A),
            ("b", cml.OBJ_B),
            ("c", cml.OBJ_C),
            ("d", cml.OBJ_D),
        ]:
            obj_p = os.path.join(tmp, f"{label}.obj")
            sz, nsec, nsym = assemble_with_native_voidas(manifest, src, obj_p)
            checks.append((f"native voidas.void assembles {label}.asm -> COFF ({sz}B)", sz > 40 and nsec >= 1))
            objs.append(obj_p)

        out_exe = os.path.join(tmp, "pure_void_toolchain.exe")
        info = cml.link_objects(objs, out_exe)
        checks.append(("native ASM voidlink links 4 native voidas objects -> PE32+", info["objects"] == 4))
        state = cml.run_pe_in_unicorn(out_exe, info["iat_rva_map"])
        checks.append(("PE32+ from native voidas+voidlink exits 0", state["exit"] == 0))
        checks.append(("PE32+ from native voidas+voidlink prints 'sum=142\\n'", state["stdout"] == b"sum=142\n"))

    failures = 0
    for name, ok in checks:
        if ok:
            print(f"ok   {name}")
        else:
            failures += 1
            print(f"FAIL {name}")
    print(f"\n{len(checks) - failures} passed, {failures} failed, {len(checks)} total")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
