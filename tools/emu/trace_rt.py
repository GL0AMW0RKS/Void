#!/usr/bin/env python3
"""Trace the kernel-call boundary of a compiled Void program.

The runtime routines call Windows entry points through the image's IAT, so every
external effect (write stdout, open/read files, exit) passes through one of seven
slots. This tool hooks those slots, prints the Win64 argument registers at each
call, and reports the return value. That is the instrument needed to localise a
failure like `WRITE_UNMAPPED` inside RT_READ_FILE: you see exactly which handle,
buffer and length the runtime passed on.

Usage:
    python3 tools/emu/trace_rt.py compiler/tests/e2e/46_read_file.void
    python3 tools/emu/trace_rt.py --file /test.txt=@some/local/file prog.void
"""

import argparse
import os
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import run_tests as rt  # noqa: E402

from unicorn import (  # noqa: E402
    Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_CODE,
)
from unicorn.x86_const import (  # noqa: E402
    UC_X86_REG_RAX, UC_X86_REG_RCX, UC_X86_REG_RDX,
    UC_X86_REG_R8, UC_X86_REG_R9, UC_X86_REG_RSP,
)

REG = {
    "rcx": UC_X86_REG_RCX, "rdx": UC_X86_REG_RDX,
    "r8": UC_X86_REG_R8, "r9": UC_X86_REG_R9,
}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("program")
    parser.add_argument("--nasm", default=os.environ.get("NASM", "nasm"))
    parser.add_argument("--file", action="append", default=[],
                        help="virtual file as /path=@hostfile")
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

    source = open(args.program, "rb").read()
    manifest, state = rt.run_compiler(source, 0)
    if manifest is None:
        print(f"compile failed: {state['stdout']!r}")
        return 1

    code_len, import_offset = struct.unpack("<QQ", manifest[:16])
    code = manifest[152:152 + code_len]

    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    uc.mem_map(rt.CODE_BASE, rt.round_up(len(code)) + 0x1000)
    uc.mem_write(rt.CODE_BASE, code)

    stubs = bytearray(0x100)
    stubs[0x00:0x06] = b"\xB8\x01\x00\x00\x00\xC3"
    stubs[0x10] = 0xC3
    stubs[0x20] = 0xF4
    stubs[0x30] = 0xC3
    stubs[0x40] = 0xC3
    stubs[0x50] = 0xC3
    stubs[0x60] = 0xC3
    stubs[0x70] = 0xC3
    uc.mem_map(rt.STUB_BASE, 0x1000)
    uc.mem_write(rt.STUB_BASE, bytes(stubs))
    uc.mem_map(CMDLINE_BUFFER, 0x1000)

    slots = {name: rt.STUB_BASE + i * 0x10 for i, name in enumerate(rt.IMPORT_NAMES)}
    iat_base = rt.CODE_BASE + import_offset + rt.IAT_ENTRY_OFFSET
    for index, name in enumerate(rt.IMPORT_NAMES):
        uc.mem_write(iat_base + index * 8, struct.pack("<Q", slots[name]))

    # minimal virtual filesystem
    files = {"/test.txt": b"hello from a file\n" * 3}
    for spec in args.file:
        path, _, host = spec.partition("=")
        if host.startswith("@"):
            files[path] = open(host[1:], "rb").read()
        else:
            files[path] = host.encode()
    handles = {}
    next_handle = [0x200]

    uc.mem_map(rt.STACK_BASE, rt.STACK_SIZE)
    uc.reg_write(UC_X86_REG_RSP, rt.STACK_BASE + rt.STACK_SIZE - 0x100)

    def cstr(address, limit=256):
        data = uc.mem_read(address, limit)
        end = data.find(b"\x00")
        return bytes(data[:end if end >= 0 else limit])

    def args_of(name):
        values = []
        for register in ("rcx", "rdx", "r8", "r9"):
            values.append(uc.reg_read(REG[register]))
        rsp = uc.reg_read(UC_X86_REG_RSP)
        stack = struct.unpack("<QQQQ", bytes(uc.mem_read(rsp + 32, 32)))
        return values, stack

    def make_hook(name):
        def hook(uc_ref, address, size, user_data):
            values, stack = args_of(name)
            print(f"call {name:14s} rcx={values[0]:#x} rdx={values[1]:#x} "
                  f"r8={values[2]:#x} r9={values[3]:#x} "
                  f"stack=[{', '.join(hex(v) for v in stack[:3])}]")
            if name == "GetStdHandle":
                uc_ref.reg_write(UC_X86_REG_RAX, 1)
            elif name == "WriteFile":
                length = values[2]
                chunk = bytes(uc_ref.mem_read(values[1], length)) if length else b""
                print(f"   -> write {chunk!r}")
                if values[3]:
                    uc_ref.mem_write(values[3], struct.pack("<I", length))
                uc_ref.reg_write(UC_X86_REG_RAX, 1)
            elif name == "CreateFileA":
                path = cstr(values[0]).decode("utf-8", "replace")
                content = files.get(path)
                if content is None:
                    print(f"   -> open {path!r} FAILED")
                    uc_ref.reg_write(UC_X86_REG_RAX, 0xFFFFFFFFFFFFFFFF)
                else:
                    handle = next_handle[0]
                    next_handle[0] += 1
                    handles[handle] = {"data": content, "pos": 0}
                    print(f"   -> open {path!r} handle={handle:#x} size={len(content)}")
                    uc_ref.reg_write(UC_X86_REG_RAX, handle)
            elif name == "GetFileSize":
                entry = handles.get(values[0])
                size = len(entry["data"]) if entry else 0
                print(f"   -> size={size}")
                uc_ref.reg_write(UC_X86_REG_RAX, size)
            elif name == "ReadFile":
                entry = handles.get(values[0])
                count = values[2]
                chunk = entry["data"][entry["pos"]:entry["pos"] + count] if entry else b""
                print(f"   -> buffer={values[1]:#x} count={count} reading={len(chunk)}")
                if entry:
                    entry["pos"] += len(chunk)
                if chunk:
                    try:
                        uc_ref.mem_write(values[1], chunk)
                    except Exception as error:  # noqa: BLE001
                        print(f"   !! mem_write({values[1]:#x}, {len(chunk)}) failed: {error}")
                if values[3]:
                    uc_ref.mem_write(values[3], struct.pack("<I", len(chunk)))
                uc_ref.reg_write(UC_X86_REG_RAX, 1)
            elif name == "CloseHandle":
                handles.pop(values[0], None)
                uc_ref.reg_write(UC_X86_REG_RAX, 1)
            elif name == "GetCommandLineA":
                uc_ref.mem_write(CMDLINE_BUFFER, CMDLINE_TEXT + b"\x00")
                uc_ref.reg_write(UC_X86_REG_RAX, CMDLINE_BUFFER)
            elif name == "ExitProcess":
                print(f"   -> exit({values[0] & 0xFF})")
                uc_ref.emu_stop()
            return True
        return hook

    for name, address in slots.items():
        uc.hook_add(UC_HOOK_CODE, make_hook(name), None, address, address)

    try:
        uc.emu_start(rt.CODE_BASE, 0xFFFFFFFFFFFFFFFF, count=50_000_000)
    except Exception as error:  # noqa: BLE001
        print(f"\nFAULT: {error}")
        print(f"  rip={uc.reg_read(0x28):#x} rsp={uc.reg_read(UC_X86_REG_RSP):#x}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
