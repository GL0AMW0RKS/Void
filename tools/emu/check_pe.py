#!/usr/bin/env python3
"""Assert the PE image that *the compiler itself* writes.

`compiler/main.asm` runs `parse -> generate_code -> generate_pe -> write file`, so the
produced .exe never passes through a linker. This tool compiles a small program inside
the emulator harness, captures the PE the compiler wrote, and checks its structure so
that claim is pinned by an executable test instead of a comment.

Usage:
    python3 tools/emu/check_pe.py [--nasm PATH]
"""

import argparse
import os
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import run_tests as rt  # noqa: E402

IMAGE_FILE_MACHINE_AMD64 = 0x8664
PE32_PLUS_MAGIC = 0x20B
IMAGE_SUBSYSTEM_WINDOWS_CUI = 3


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--nasm", default=os.environ.get("NASM", "nasm"))
    args = parser.parse_args()

    os.makedirs(rt.WORK_DIR, exist_ok=True)
    build = subprocess.run(
        [sys.executable, os.path.join(rt.REPO_ROOT, "tools", "emu", "build_flat.py"),
         "--nasm", args.nasm],
        capture_output=True, text=True,
    )
    if build.returncode != 0:
        print(build.stdout, build.stderr)
        return 1

    manifest, state = rt.run_compiler(b'print("hello from a PE")\n', 0)
    if manifest is None:
        print(f"compile failed: {state['stdout']!r}")
        return 1
    raw = rt.LAST_PE
    if not raw or len(raw) < 16:
        print("FAIL the compiler did not write a PE image")
        return 1

    declared, = struct.unpack("<Q", raw[:8])
    pe = raw[8:8 + declared]
    checks = []

    def check(name, condition, detail=""):
        checks.append((name, bool(condition), detail))

    check("size matches the declared length", len(pe) == declared, f"{len(pe)} vs {declared}")
    check("DOS signature 'MZ'", pe[:2] == b"MZ", pe[:2])
    e_lfanew, = struct.unpack("<I", pe[60:64])
    check("e_lfanew points at the PE header", 0 < e_lfanew < len(pe) - 4, hex(e_lfanew))
    check("PE signature", pe[e_lfanew:e_lfanew + 4] == b"PE\x00\x00", pe[e_lfanew:e_lfanew + 4])

    coff = e_lfanew + 4
    machine, = struct.unpack("<H", pe[coff:coff + 2])
    sections, = struct.unpack("<H", pe[coff + 2:coff + 4])
    optional_size, = struct.unpack("<H", pe[coff + 16:coff + 18])
    check("machine is AMD64", machine == IMAGE_FILE_MACHINE_AMD64, hex(machine))
    check("exactly one section", sections == 1, sections)
    check("optional header is PE32+ sized", optional_size == 0xF0, hex(optional_size))

    opt = coff + 20
    magic, = struct.unpack("<H", pe[opt:opt + 2])
    entry_rva, = struct.unpack("<I", pe[opt + 16:opt + 20])
    image_base, = struct.unpack("<Q", pe[opt + 24:opt + 32])
    subsystem, = struct.unpack("<H", pe[opt + 68:opt + 70])
    check("optional header magic is PE32+", magic == PE32_PLUS_MAGIC, hex(magic))
    check("image base is the expected 0x140000000", image_base == 0x140000000, hex(image_base))
    check("subsystem is console", subsystem == IMAGE_SUBSYSTEM_WINDOWS_CUI, subsystem)

    section = opt + optional_size
    virt_size, virt_addr, raw_size, raw_ptr = struct.unpack("<IIII", pe[section + 8:section + 24])
    check("section has code and data", virt_size > 0 and raw_size > 0,
          f"vsize={virt_size} raw={raw_size}")
    check("entry point lies inside the section",
          virt_addr <= entry_rva < virt_addr + max(virt_size, 1), hex(entry_rva))

    # the import directory must be present: the image calls kernel32 only
    import_dir_rva, import_dir_size = struct.unpack("<II", pe[opt + 112 + 8:opt + 112 + 16])
    check("import directory is present", import_dir_rva != 0 and import_dir_size != 0,
          f"rva={hex(import_dir_rva)} size={import_dir_size}")
    code = pe[raw_ptr:raw_ptr + raw_size]
    check("imports kernel32 only",
          b"kernel32.dll" in code and b"msvcrt" not in code,
          "kernel32 present, no CRT")

    descriptor = raw_ptr + import_dir_rva - virt_addr
    lookup, _, _, dll, iat = struct.unpack_from("<5I", pe, descriptor)
    def name_at(rva):
        pos = raw_ptr + rva - virt_addr
        return pe[pos:pe.index(0, pos)].decode("ascii")
    check("import DLL name", name_at(dll) == "kernel32.dll")
    for table in (lookup, iat):
        entries = struct.unpack_from(f"<{len(rt.IMPORT_NAMES) + 1}Q", pe, raw_ptr + table - virt_addr)
        names = [name_at(entry + 2) for entry in entries[:-1]]
        check("import names resolve through thunk RVAs", names == rt.IMPORT_NAMES and entries[-1] == 0)
    failures = 0
    for name, ok, detail in checks:
        if ok:
            print(f"ok   {name}")
        else:
            failures += 1
            print(f"FAIL {name}  ({detail})")

    print(f"\n{len(checks) - failures} passed, {failures} failed, {len(checks)} total")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
