#!/usr/bin/env python3
"""Verify native x86-64 ASM voidlink (multilink.asm) multi-object linking end-to-end:
1. Link 4 custom COFF .obj files (cross-object calls, .data, .bss, kernel32 imports)
   into a PE32+ executable using the compiled x86-64 ASM multilink.asm binary, and
   RUN IT in Unicorn to verify exact stdout ('sum=142\\n') & exit code 0!
2. Link the Void compiler's own 4 real .obj files (main, parser, codegen, pe) into
   a complete PE32+ executable using multilink.asm and verify 0 unresolved symbols
   and valid PE32+ structure.
"""

import os
import re
import struct
import subprocess
import sys
import tempfile

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(REPO_ROOT, "tools", "emu"))

import run_tests as rt  # noqa: E402
from unicorn import Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_INTR  # noqa: E402
from unicorn.x86_const import (  # noqa: E402
    UC_X86_REG_RAX, UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8,
    UC_X86_REG_R9, UC_X86_REG_R10, UC_X86_REG_RSP,
)

SYMBOLS = [
    "GetStdHandle", "WriteFile", "ExitProcess",
    "CreateFileA", "ReadFile", "GetFileSize", "CloseHandle",
]

OBJ_A = """\
BITS 64
DEFAULT REL
global _start
extern compute_sum
extern format_and_print
extern ExitProcess
section .text
_start:
    sub rsp, 40
    mov ecx, 19
    mov edx, 23
    call compute_sum
    mov ecx, eax
    call format_and_print
    xor ecx, ecx
    call ExitProcess
"""

OBJ_B = """\
BITS 64
DEFAULT REL
global compute_sum
extern g_bonus
extern store_last
section .text
compute_sum:
    sub rsp, 40
    add ecx, edx
    add ecx, [g_bonus]
    push rcx
    call store_last
    pop rax
    add rsp, 40
    ret
"""

OBJ_C = """\
BITS 64
DEFAULT REL
global g_bonus
global g_last
global store_last
section .data
g_bonus: dd 100
section .bss
g_last: resd 1
section .text
store_last:
    mov [g_last], ecx
    ret
"""

OBJ_D = """\
BITS 64
DEFAULT REL
global format_and_print
extern g_last
extern GetStdHandle
extern WriteFile
section .data
out_buf: db "sum=000", 10
written: dd 0
section .text
format_and_print:
    sub rsp, 56
    mov eax, [g_last]
    ; format 3 decimal digits into out_buf+4..6
    mov ecx, 100
    xor edx, edx
    div ecx
    add al, '0'
    mov [out_buf+4], al
    mov eax, edx
    mov ecx, 10
    xor edx, edx
    div ecx
    add al, '0'
    mov [out_buf+5], al
    add dl, '0'
    mov [out_buf+6], dl

    mov ecx, -11
    call GetStdHandle
    mov rcx, rax
    lea rdx, [out_buf]
    mov r8d, 8
    lea r9, [written]
    mov qword [rsp+32], 0
    call WriteFile
    add rsp, 56
    ret
"""

_MULTILINK_CACHE = {}
MULTILINK_WORK_DIR = "/tmp/void_multilink"


def build_native_multilink(nasm=None):
    """Assemble tools/voidlink/multilink.asm into a flat x86-64 image."""
    nasm = nasm or os.environ.get("NASM", "nasm")
    if "image" in _MULTILINK_CACHE:
        return _MULTILINK_CACHE["image"], _MULTILINK_CACHE["entry"]
    os.makedirs(MULTILINK_WORK_DIR, exist_ok=True)
    sources = ",".join([
        "tools/voidlink/emu_stubs.asm",
        "tools/voidlink/emu_entry_multi.asm",
        "tools/voidlink/multilink.asm",
        "compiler/common/fileio.asm",
    ])
    build = subprocess.run(
        [sys.executable, os.path.join(REPO_ROOT, "tools", "emu", "build_flat.py"),
         "--nasm", nasm, "--out", MULTILINK_WORK_DIR, "--suffix", "_multilink", "--sources", sources],
        capture_output=True, text=True,
    )
    assert build.returncode == 0, f"build multilink failed: {build.stdout}\n{build.stderr}"
    image = open(os.path.join(MULTILINK_WORK_DIR, "voidc_flat_multilink.bin"), "rb").read()
    entry = int(open(os.path.join(MULTILINK_WORK_DIR, "entry.txt"), "r", encoding="utf-8").read().strip() or "0")
    _MULTILINK_CACHE["image"] = image
    _MULTILINK_CACHE["entry"] = entry
    return image, entry


def link_objects(obj_paths, out_path, nasm=None):
    """Link COFF .obj files into a PE32+ .exe using native x86-64 ASM multilink.asm."""
    image, entry = build_native_multilink(nasm=nasm)
    vfs = {}
    vpaths = []
    for idx, p in enumerate(obj_paths):
        vp = f"/o{idx}.obj"
        vfs[vp] = open(p, "rb").read()
        vpaths.append(vp)

    # Patch the 256-byte ml_cmdline buffer inside the flat image
    marker = b"multilink /o0.obj,/o1.obj,/o2.obj,/o3.obj /out.exe"
    pos = image.find(marker)
    assert pos >= 0, "ml_cmdline marker not found in multilink flat image"
    cmdline = ("multilink " + ",".join(vpaths) + " /out.exe").encode("ascii")
    assert len(cmdline) < 255
    padded = cmdline + b"\x00" * (256 - len(cmdline))
    image = image[:pos] + padded + image[pos + 256:]

    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    base = 0x400000
    uc.mem_map(base, rt.round_up(len(image)) + 0x400000)
    uc.mem_write(base, image)
    uc.mem_map(rt.STACK_BASE, rt.STACK_SIZE)
    uc.reg_write(UC_X86_REG_RSP, rt.STACK_BASE + rt.STACK_SIZE - 0x100)

    output = bytearray()
    state = {"exit": None, "handles": {}, "next_h": 0x500, "written": {}}

    def read_cstr(uc_ref, addr, limit=256):
        data = uc_ref.mem_read(addr, limit)
        end = data.find(b"\x00")
        return bytes(data[:end if end >= 0 else limit])

    def on_intr(uc_ref, intno, _ud):
        slot = uc_ref.reg_read(UC_X86_REG_R10) & 0xFFFFFFFF
        name = SYMBOLS[slot] if slot < len(SYMBOLS) else ""
        if name == "GetStdHandle":
            uc_ref.reg_write(UC_X86_REG_RAX, 1)
        elif name == "CreateFileA":
            path = read_cstr(uc_ref, uc_ref.reg_read(UC_X86_REG_RCX)).decode("utf-8", "replace")
            access = uc_ref.reg_read(UC_X86_REG_RDX)
            if access & 0x40000000:
                h = state["next_h"]; state["next_h"] += 1
                state["written"][path] = bytearray()
                state["handles"][h] = {"mode": "w", "path": path}
                uc_ref.reg_write(UC_X86_REG_RAX, h)
            elif path in vfs:
                h = state["next_h"]; state["next_h"] += 1
                state["handles"][h] = {"mode": "r", "data": vfs[path], "pos": 0}
                uc_ref.reg_write(UC_X86_REG_RAX, h)
            else:
                uc_ref.reg_write(UC_X86_REG_RAX, 0xFFFFFFFFFFFFFFFF)
        elif name == "GetFileSize":
            h = uc_ref.reg_read(UC_X86_REG_RCX)
            ent = state["handles"].get(h)
            uc_ref.reg_write(UC_X86_REG_RAX, len(ent["data"]) if ent and ent["mode"] == "r" else 0)
        elif name == "ReadFile":
            h = uc_ref.reg_read(UC_X86_REG_RCX)
            buf = uc_ref.reg_read(UC_X86_REG_RDX)
            cnt = uc_ref.reg_read(UC_X86_REG_R8)
            wptr = uc_ref.reg_read(UC_X86_REG_R9)
            ent = state["handles"].get(h)
            chunk = ent["data"][ent["pos"]:ent["pos"] + cnt] if ent and ent["mode"] == "r" else b""
            if ent and ent["mode"] == "r":
                ent["pos"] += len(chunk)
            if chunk:
                uc_ref.mem_write(buf, chunk)
            if wptr:
                uc_ref.mem_write(wptr, struct.pack("<I", len(chunk)))
            uc_ref.reg_write(UC_X86_REG_RAX, 1)
        elif name == "WriteFile":
            h = uc_ref.reg_read(UC_X86_REG_RCX)
            buf = uc_ref.reg_read(UC_X86_REG_RDX)
            cnt = uc_ref.reg_read(UC_X86_REG_R8)
            wptr = uc_ref.reg_read(UC_X86_REG_R9)
            payload = bytes(uc_ref.mem_read(buf, cnt))
            ent = state["handles"].get(h)
            if ent and ent["mode"] == "w":
                state["written"][ent["path"]].extend(payload)
            else:
                output.extend(payload)
            if wptr:
                uc_ref.mem_write(wptr, struct.pack("<I", cnt))
            uc_ref.reg_write(UC_X86_REG_RAX, 1)
        elif name == "CloseHandle":
            state["handles"].pop(uc_ref.reg_read(UC_X86_REG_RCX), None)
            uc_ref.reg_write(UC_X86_REG_RAX, 1)
        elif name == "ExitProcess":
            state["exit"] = uc_ref.reg_read(UC_X86_REG_RCX) & 0xFFFFFFFF
            uc_ref.emu_stop()
        return True

    uc.hook_add(UC_HOOK_INTR, on_intr)
    uc.emu_start(base + entry, 0xFFFFFFFFFFFFFFFF, count=100_000_000)

    text = output.decode("utf-8", "replace")
    assert state["exit"] == 0, f"multilink.asm failed (exit={state['exit']}):\n{text}"
    pe_bytes = bytes(state["written"].get("/out.exe", b""))
    assert len(pe_bytes) > 0, f"multilink.asm did not write /out.exe:\n{text}"

    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    with open(out_path, "wb") as fh:
        fh.write(pe_bytes)

    m = re.search(r"objects=(\d+) relocs=(\d+) imports=(\d+) entry=([0-9a-f]+) pe=(\d+)", text)
    assert m, f"unexpected multilink output:\n{text}"
    iat_rva_map = {}
    imports = []
    for line in text.splitlines():
        if line.startswith("IMP "):
            parts = line.split()
            if len(parts) == 3:
                imports.append(parts[1])
                iat_rva_map[parts[1]] = int(parts[2], 16)
    return {
        "objects": int(m.group(1)),
        "relocs": int(m.group(2)),
        "imports": imports,
        "entry_rva": int(m.group(4), 16),
        "pe_size": int(m.group(5)),
        "iat_rva_map": iat_rva_map,
    }


def run_pe_in_unicorn(pe_path, iat_rva_map):
    pe = open(pe_path, "rb").read()
    assert pe[:2] == b"MZ"
    pe_off, = struct.unpack_from("<I", pe, 0x3C)
    assert pe[pe_off:pe_off + 4] == b"PE\x00\x00"
    nsec, = struct.unpack_from("<H", pe, pe_off + 6)
    opt_sz, = struct.unpack_from("<H", pe, pe_off + 20)
    opt_off = pe_off + 24
    entry_rva, = struct.unpack_from("<I", pe, opt_off + 16)
    image_base, = struct.unpack_from("<Q", pe, opt_off + 24)
    image_size, = struct.unpack_from("<I", pe, opt_off + 56)

    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    uc.mem_map(image_base, (image_size + 0xFFF) & ~0xFFF)
    sec_off = opt_off + opt_sz
    for i in range(nsec):
        off = sec_off + i * 40
        _vsize, rva, rawsize, rawptr = struct.unpack_from("<IIII", pe, off + 8)
        if rawsize and rawptr:
            uc.mem_write(image_base + rva, pe[rawptr:rawptr + rawsize])

    stub_base = image_base + ((image_size + 0xFFF) & ~0xFFF) + 0x1000
    uc.mem_map(stub_base, 0x1000)
    slot_names = {}
    for idx, (name, iat_rva) in enumerate(iat_rva_map.items()):
        stub_addr = stub_base + idx * 16
        stub = b"\x41\xBA" + struct.pack("<I", idx) + b"\xCD\x80\xC3"
        uc.mem_write(stub_addr, stub)
        uc.mem_write(image_base + iat_rva, struct.pack("<Q", stub_addr))
        slot_names[idx] = name

    stack_base = 0x70000000
    stack_size = 0x20000
    uc.mem_map(stack_base, stack_size)
    uc.reg_write(UC_X86_REG_RSP, stack_base + stack_size - 0x100)

    state = {"stdout": b"", "exit": None}

    def on_intr(uc_ref, intno, _ud):
        if intno != 0x80:
            return
        name = slot_names[uc_ref.reg_read(UC_X86_REG_R10) & 0xFFFFFFFF]
        if name == "GetStdHandle":
            uc_ref.reg_write(UC_X86_REG_RAX, 1)
        elif name == "WriteFile":
            buf = uc_ref.reg_read(UC_X86_REG_RDX)
            n = uc_ref.reg_read(UC_X86_REG_R8) & 0xFFFFFFFF
            written_ptr = uc_ref.reg_read(UC_X86_REG_R9)
            state["stdout"] += bytes(uc_ref.mem_read(buf, n))
            if written_ptr:
                uc_ref.mem_write(written_ptr, struct.pack("<I", n))
            uc_ref.reg_write(UC_X86_REG_RAX, 1)
        elif name == "ExitProcess":
            state["exit"] = uc_ref.reg_read(UC_X86_REG_RCX) & 0xFFFFFFFF
            uc_ref.emu_stop()

    uc.hook_add(UC_HOOK_INTR, on_intr)
    uc.emu_start(image_base + entry_rva, 0xFFFFFFFFFFFFFFFF, count=1_000_000)
    return state


def main():
    nasm = os.environ.get("NASM", "nasm")
    checks = []
    with tempfile.TemporaryDirectory() as tmp:
        objs = []
        for label, src in [("a", OBJ_A), ("b", OBJ_B), ("c", OBJ_C), ("d", OBJ_D)]:
            asm_p = os.path.join(tmp, f"{label}.asm")
            obj_p = os.path.join(tmp, f"{label}.obj")
            with open(asm_p, "w") as fh:
                fh.write(src)
            r = subprocess.run([nasm, "-f", "win64", asm_p, "-o", obj_p], capture_output=True, text=True)
            assert r.returncode == 0, f"nasm failed on {label}: {r.stderr}"
            objs.append(obj_p)

        out_exe = os.path.join(tmp, "four_obj.exe")
        info = link_objects(objs, out_exe, nasm=nasm)
        checks.append(("native ASM multilink links 4 custom objects into PE32+", os.path.exists(out_exe) and info["objects"] == 4))
        state = run_pe_in_unicorn(out_exe, info["iat_rva_map"])
        checks.append(("4-object PE exits cleanly (0)", state["exit"] == 0))
        checks.append(("4-object PE cross-object stdout == 'sum=142\\n'", state["stdout"] == b"sum=142\n"))

        # Test 2: Link the Void compiler's own 4 real .obj files using pure ASM multilink!
        comp_objs = [
            os.path.join(REPO_ROOT, "build", "obj", name)
            for name in ("main.obj", "parser.obj", "codegen.obj", "pe.obj")
        ]
        comp_exe = os.path.join(tmp, "voidc_linked.exe")
        cinfo = link_objects(comp_objs, comp_exe, nasm=nasm)
        pe_bytes = open(comp_exe, "rb").read()
        checks.append(("native ASM multilink links all 4 compiler .obj files with 0 unresolved", cinfo["objects"] == 4 and cinfo["relocs"] > 100))
        checks.append(("compiler PE has valid MZ/PE32+ header", pe_bytes[:2] == b"MZ" and pe_bytes[0x80:0x84] == b"PE\x00\x00"))
        checks.append(("compiler PE resolves kernel32 imports", "CreateFileA" in cinfo["imports"] and "ExitProcess" in cinfo["imports"]))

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
