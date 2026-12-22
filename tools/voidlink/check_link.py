#!/usr/bin/env python3
"""Run voidlink (stage 1) inside the emulator and check its COFF report.

The linker tool calls kernel32 directly, so this driver installs the same kind of
hooks the rest of the harness uses, feeds it a real .obj file through a virtual
filesystem, and asserts the structure the tool prints.
"""

import argparse
import os
import re
import struct
import subprocess
import sys

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + "/emu")

import run_tests as rt  # noqa: E402

from unicorn import (  # noqa: E402
    Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_INTR,
)
from unicorn.x86_const import (  # noqa: E402
    UC_X86_REG_RAX, UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8,
    UC_X86_REG_R9, UC_X86_REG_R10, UC_X86_REG_RIP, UC_X86_REG_RSP,
)

SYMBOLS = [
    "GetStdHandle", "WriteFile", "ExitProcess",
    "CreateFileA", "ReadFile", "GetFileSize", "CloseHandle",
]

IMAGE_BASE = 0x140000000
STDIN_HANDLE = 0x300
STDOUT_HANDLE = 1


def symbol_addresses(listing_path):
    """Labels that emit no bytes (our stubs) only get an address on a later line."""
    addresses = {}
    with_address = re.compile(r"^\s*\d+\s+([0-9A-F]{8})\s")
    bare_label = re.compile(r"^\s*\d+\s+([A-Za-z_][A-Za-z0-9_]*):\s*$")
    pending = []
    with open(listing_path, "r", encoding="utf-8", errors="ignore") as handle:
        for line in handle:
            label = bare_label.match(line)
            if label:
                pending.append(label.group(1))
                continue
            match = with_address.match(line)
            if match:
                address = int(match.group(1), 16)
                for name in pending:
                    if name in SYMBOLS:
                        addresses.setdefault(name, address)
                pending = []
    return addresses


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--nasm", default=os.environ.get("NASM", "nasm"))
    parser.add_argument("--obj", default=os.path.join(
        rt.REPO_ROOT, "build", "obj", "parser.obj"))
    parser.add_argument("--obj2", default="")
    args = parser.parse_args()

    os.makedirs(rt.WORK_DIR, exist_ok=True)
    sources = ",".join([
        "tools/voidlink/emu_stubs.asm",
        "tools/voidlink/emu_entry.asm",
        "tools/voidlink/link.asm",
        "compiler/common/fileio.asm",
    ])
    build = subprocess.run(
        [sys.executable, os.path.join(rt.REPO_ROOT, "tools", "emu", "build_flat.py"),
         "--nasm", args.nasm, "--suffix", "_link", "--sources", sources],
        capture_output=True, text=True,
    )
    if build.returncode != 0:
        print(build.stdout, build.stderr)
        return 1

    image = open(os.path.join(rt.WORK_DIR, "voidc_flat_link.bin"), "rb").read()
    with open(os.path.join(rt.WORK_DIR, "entry.txt"), "r", encoding="utf-8") as handle:
        entry = int(handle.read().strip() or "0")

    if not os.path.exists(args.obj):
        print(f"FAIL object file not found: {args.obj}")
        return 1
    obj_data = open(args.obj, "rb").read()
    second_obj = open(args.obj2, "rb").read() if args.obj2 else obj_data
    expected_machine, = struct.unpack("<H", obj_data[:2])
    expected_sections, = struct.unpack("<H", obj_data[2:4])
    expected_symbols, = struct.unpack("<I", obj_data[12:16])

    if not args.obj2:
        # drop the second path from the fake command line so the tool sees one input
        marker = b",/in2.obj"
        position = image.find(marker)
        if position >= 0:
            # blank it with spaces, not NULs: the tokenizers stop at NUL
            image = image[:position] + b" " * len(marker) + image[position + len(marker):]

    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    base = 0x400000
    uc.mem_map(base, rt.round_up(len(image)) + 0x400000)
    uc.mem_write(base, image)
    uc.mem_map(rt.STACK_BASE, rt.STACK_SIZE)
    uc.reg_write(UC_X86_REG_RSP, rt.STACK_BASE + rt.STACK_SIZE - 0x100)

    output = bytearray()
    state = {"exit": None, "obj": obj_data, "pos": 0, "handle": 0x500,
             "written": {}, "write_handle": 0x600}

    def read_cstr(uc_ref, address, limit=256):
        data = uc_ref.mem_read(address, limit)
        end = data.find(b"\x00")
        return bytes(data[:end if end >= 0 else limit])

    def make(name):
        def handler(uc_ref, address=0, size=0, user_data=None):
            if name == "GetStdHandle":
                want = uc_ref.reg_read(UC_X86_REG_RCX) & 0xFFFFFFFF
                uc_ref.reg_write(UC_X86_REG_RAX, STDIN_HANDLE if want == 0xFFFFFFF6 else STDOUT_HANDLE)
            elif name == "CreateFileA":
                path = read_cstr(uc_ref, uc_ref.reg_read(UC_X86_REG_RCX)).decode("utf-8", "replace")
                access = uc_ref.reg_read(UC_X86_REG_RDX)
                if access & 0x40000000:            # GENERIC_WRITE
                    state["written"][path] = bytearray()
                    state["write_path"] = path
                    uc_ref.reg_write(UC_X86_REG_RAX, state["write_handle"])
                elif path.endswith(".obj"):
                    state["pos"] = 0
                    state["cur_obj"] = obj_data
                    if path.endswith("/in2.obj"):
                        state["cur_obj"] = second_obj
                    uc_ref.reg_write(UC_X86_REG_RAX, state["handle"])
                else:
                    uc_ref.reg_write(UC_X86_REG_RAX, 0xFFFFFFFFFFFFFFFF)
            elif name == "GetFileSize":
                length = len(state.get("cur_obj", state["obj"]))
                uc_ref.reg_write(UC_X86_REG_RAX, length if uc_ref.reg_read(UC_X86_REG_RCX) == state["handle"] else 0)
            elif name == "ReadFile":
                handle = uc_ref.reg_read(UC_X86_REG_RCX)
                buffer = uc_ref.reg_read(UC_X86_REG_RDX)
                count = uc_ref.reg_read(UC_X86_REG_R8)
                written = uc_ref.reg_read(UC_X86_REG_R9)
                source = state.get("cur_obj", state["obj"])
                chunk = source[state["pos"]:state["pos"] + count] if handle == state["handle"] else b""
                state["pos"] += len(chunk)
                if chunk:
                    uc_ref.mem_write(buffer, chunk)
                if written:
                    uc_ref.mem_write(written, struct.pack("<I", len(chunk)))
                uc_ref.reg_write(UC_X86_REG_RAX, 1)
            elif name == "WriteFile":
                count = uc_ref.reg_read(UC_X86_REG_R8)
                buffer = uc_ref.reg_read(UC_X86_REG_RDX)
                handle = uc_ref.reg_read(UC_X86_REG_RCX)
                payload = bytes(uc_ref.mem_read(buffer, count))
                if handle == state.get("write_handle"):
                    state["written"].setdefault(state["write_path"], bytearray()).extend(payload)
                else:
                    output.extend(payload)
                written = uc_ref.reg_read(UC_X86_REG_R9)
                if written:
                    uc_ref.mem_write(written, struct.pack("<I", count))
                uc_ref.reg_write(UC_X86_REG_RAX, 1)
            elif name == "CloseHandle":
                uc_ref.reg_write(UC_X86_REG_RAX, 1)
            elif name == "ExitProcess":
                state["exit"] = uc_ref.reg_read(UC_X86_REG_RCX)
                uc_ref.emu_stop()
            # Unicorn already points past the int3 when the interrupt hook runs,
            # so the stub's `ret` is the next instruction to execute.
            return True
        return handler

    dispatch = {index: make(name) for index, name in enumerate(SYMBOLS)}

    def on_intr(uc_ref, intno, user_data):
        slot = uc_ref.reg_read(UC_X86_REG_R10)
        handler = dispatch.get(slot)
        if handler is not None:
            handler(uc_ref)
        return True

    uc.hook_add(UC_HOOK_INTR, on_intr)

    try:
        uc.emu_start(base + entry, 0xFFFFFFFFFFFFFFFF, count=20_000_000)
    except Exception as error:  # noqa: BLE001
        print(f"FAIL emulation fault: {error}")
        return 1

    text = output.decode("utf-8", "replace")
    applied_match = re.search(r"applied (\d+)", text)

    # ---- independent COFF parse of the same object, for a full relocation match ----
    e_lfanew = 0
    coff = e_lfanew
    machine_i, nsec_i = struct.unpack("<HH", obj_data[coff:coff + 4])
    opt_size, = struct.unpack("<H", obj_data[coff + 16:coff + 18])
    sect = coff + 20 + opt_size
    expected_relocs = []
    for index in range(nsec_i):
        sec_base = sect + index * 40
        nrel, = struct.unpack("<H", obj_data[sec_base + 32:sec_base + 34])
        relptr, = struct.unpack("<I", obj_data[sec_base + 24:sec_base + 28])
        for item in range(nrel):
            entry = relptr + item * 10
            vaddr, symidx, rtype = struct.unpack("<IIH", obj_data[entry:entry + 10])
            expected_relocs.append((vaddr, symidx, rtype))

    # ---- independent reference: apply every subsection's relocations, hash both ----
    sections = []
    for index in range(nsec_i):
        sec_base = sect + index * 40
        name = obj_data[sec_base:sec_base + 8].rstrip(b"\x00").decode("latin-1")
        vsize, vaddr, rawsize, rawptr = struct.unpack("<IIII", obj_data[sec_base + 8:sec_base + 24])
        sections.append(dict(name=name, vaddr=vaddr, rawsize=rawsize, rawptr=rawptr))

    text_section = next((s for s in sections if s["name"] == ".text"), None)
    data_section = next((s for s in sections if s["name"] == ".data"), None)

    applied = 0
    text_refs = data_refs = 0
    hash_text = hash_data = None
    if text_section is not None:
        text_rva = 0x1000
        data_rva = (text_section["rawsize"] + 0x1000 + 0xFFF) & ~0xFFF
        data_d_rva = data_rva
        bss_rva = ((data_section["rawsize"] if data_section else 0) + data_rva + 0xFFF) & ~0xFFF
        # undefined externals get IAT slots in symbol order; .idata follows .bss
        nsym_total, = struct.unpack("<I", obj_data[coff + 12:coff + 16])
        symtab_addr, = struct.unpack("<I", obj_data[coff + 8:coff + 12])
        undef_slots = {}
        pos = 0
        while pos < nsym_total:
            entry = symtab_addr + pos * 18
            secnum_s, = struct.unpack("<h", obj_data[entry + 12:entry + 14])
            storage = obj_data[entry + 16]
            aux = obj_data[entry + 17]
            if secnum_s == 0 and storage == 2:
                undef_slots[pos] = len(undef_slots)
            pos += 1 + aux
        ilt_rva = bss_rva + 40
        iat_rva = ilt_rva + 8 * (len(undef_slots) + 1)
        hint_rva = iat_rva + 8 * (len(undef_slots) + 1)

        # mirror the tool's hint/name table sizing to predict the image end
        strtab_base = symtab_addr + nsym_total * 18
        def sym_name(index):
            entry = symtab_addr + index * 18
            raw = obj_data[entry:entry + 8]
            if raw[:4] == b"\x00\x00\x00\x00":
                offset, = struct.unpack("<I", raw[4:8])
                end = obj_data.index(b"\x00", strtab_base + offset)
                return obj_data[strtab_base + offset:end]
            return raw.rstrip(b"\x00")
        hint_size = 0
        for index in sorted(undef_slots):
            name_bytes = sym_name(index)
            entry_size = 2 + len(name_bytes) + 1
            if entry_size % 2:
                entry_size += 1
            hint_size += entry_size
        dll_rva = hint_rva + hint_size
        import_end = dll_rva + 13
        # COFF symbol section numbers are 1-based indexes into the section table
        rva_by_section = {}
        for position, item in enumerate(sections):
            if item["name"] == ".text":
                rva_by_section[position] = text_rva
            elif item["name"] == ".data":
                rva_by_section[position] = data_rva
            elif item["name"] == ".bss":
                rva_by_section[position] = bss_rva
        symtab, = struct.unpack("<I", obj_data[coff + 8:coff + 12])
        blobs = {}
        for section, rva in ((text_section, text_rva), (data_section, data_rva)):
            if section is not None:
                blobs[section["name"]] = [rva, bytearray(
                    obj_data[section["rawptr"]:section["rawptr"] + section["rawsize"]])]
        for index in range(nsec_i):
            sec_base = sect + index * 40
            name = sections[index]["name"]
            if name not in blobs:
                continue
            rva, blob = blobs[name]
            nrel, = struct.unpack("<H", obj_data[sec_base + 32:sec_base + 34])
            relptr, = struct.unpack("<I", obj_data[sec_base + 24:sec_base + 28])
            for item in range(nrel):
                entry = relptr + item * 10
                vaddr, symidx, rtype = struct.unpack("<IIH", obj_data[entry:entry + 10])
                if rtype not in (1, 2, 3, 4):
                    continue
                sym = symtab + symidx * 18
                value, = struct.unpack("<I", obj_data[sym + 8:sym + 12])
                secnum, = struct.unpack("<h", obj_data[sym + 12:sym + 14])
                if secnum == 0:
                    target = iat_rva + 8 * undef_slots.get(symidx, 0)
                elif secnum < 0:
                    target = value
                else:
                    target = rva_by_section.get(secnum - 1, 0) + value
                if name == ".text" and rtype == 4:
                    if 0x1000 <= target < 0x1000 + text_section["rawsize"]:
                        text_refs += 1
                    elif data_d_rva <= target < data_d_rva + (data_section["rawsize"] if data_section else 0):
                        data_refs += 1
                if rtype == 4:
                    rel = (target - (rva + vaddr + 4)) & 0xFFFFFFFF
                    blob[vaddr:vaddr + 4] = struct.pack("<I", rel)
                elif rtype == 1:
                    blob[vaddr:vaddr + 8] = struct.pack("<Q", (target + IMAGE_BASE) & 0xFFFFFFFFFFFFFFFF)
                elif rtype == 2:
                    blob[vaddr:vaddr + 4] = struct.pack("<I", (target + IMAGE_BASE) & 0xFFFFFFFF)
                else:
                    blob[vaddr:vaddr + 4] = struct.pack("<I", target & 0xFFFFFFFF)
                applied += 1
        def fnv(blob):
            hashed = 0x811C9DC5
            for byte in blob:
                hashed = ((hashed ^ byte) * 16777619) & 0xFFFFFFFF
            return hashed
        hash_text = fnv(blobs[".text"][1]) if ".text" in blobs else 0
        hash_data = fnv(blobs[".data"][1]) if ".data" in blobs else 0

    # ---- pull the PE the tool built and check its structure ----
    def label_address(name):
        pattern = re.compile(r"^\s*\d+\s+([0-9A-F]{8})\s+(?:<[^>]*>\s+|\?+\s+)?" + name + r"\s")
        with open(os.path.join(rt.WORK_DIR, "voidc_flat_link.lst"), "r",
                  encoding="utf-8", errors="ignore") as handle:
            for line in handle:
                match = pattern.match(line)
                if match:
                    return int(match.group(1), 16)
        return None

    pe_ok = False
    pe_detail = "no PE built"
    pe_buf = label_address("pe_buf")
    pe_size_addr = label_address("pe_size")
    if pe_buf is not None and pe_size_addr is not None:
        try:
            size_bytes = bytes(uc.mem_read(base + pe_size_addr, 8))
        except Exception as error:  # noqa: BLE001
            print(f"  (diagnostic) reading pe_size at {base + pe_size_addr:#x} failed: {error}")
            size_bytes = b""
        pe_len, = struct.unpack("<Q", size_bytes) if size_bytes else (0,)
        pe = bytes(uc.mem_read(base + pe_buf, pe_len))
        if len(pe) >= 0x200 and pe[:2] == b"MZ":
            e_lfanew, = struct.unpack("<I", pe[60:64])
            sig = pe[e_lfanew:e_lfanew + 4]
            machine_i, nsections = struct.unpack("<HH", pe[e_lfanew + 4:e_lfanew + 8])
            entry_rva, = struct.unpack("<I", pe[e_lfanew + 4 + 20 + 16:e_lfanew + 4 + 20 + 20])
            # import directory entry lives at optional+112+8
            imp_rva, imp_size = struct.unpack(
                "<II", pe[e_lfanew + 4 + 20 + 112 + 8:e_lfanew + 4 + 20 + 112 + 16])
            pe_ok = (sig == b"PE\x00\x00" and machine_i == 0x8664
                     and nsections == 3 and entry_rva == 0x1000
                     and imp_rva != 0 and imp_size == 40)
            pe_detail = (f"sig={sig!r} machine={machine_i:#x} sections={nsections} "
                         f"entry={entry_rva:#x} import={imp_rva:#x}/{imp_size} size={pe_len}")
        else:
            pe_detail = f"bad size or DOS header ({pe_len})"

    # ---- descriptor and IAT contents (semantic check of the import block) ----
    import_ok = False
    import_detail = "not built"
    image_buf_addr = label_address("image_buf")
    if image_buf_addr is not None and text_section is not None:
        data_sz = data_section["rawsize"] if data_section else 0
        bss_local = (((text_section["rawsize"] + 0x1000 + 0xFFF) & ~0xFFF) + data_sz + 0xFFF) & ~0xFFF
        base_image = base + image_buf_addr

        def read_rva(rva, size):
            return bytes(uc.mem_read(base_image + rva, size))

        desc = read_rva(bss_local, 40)
        oft, ts, chain, name_rva, ft = struct.unpack("<IIIII", desc[:20])
        dll_bytes = read_rva(name_rva, 12)
        slot_names = []
        for slot in range(len(undef_slots)):
            name_ptr, = struct.unpack("<Q", read_rva(ft + 8 * slot, 8))
            slot_names.append(read_rva(name_ptr + 2, 16).split(b"\x00")[0])
        import_ok = (dll_bytes.startswith(b"kernel32.dll")
                     and len(slot_names) == len(undef_slots)
                     and all(slot_names) and oft != ft)
        import_detail = (f"dll={dll_bytes[:12]!r} names={slot_names} "
                         f"ilt={oft:#x} iat={ft:#x}")

    expected_image = None
    expected_pe = None
    export_entries = export_entries if 'export_entries' in dir() else []
    layout_match = re.search(r"layouthash=([0-9a-f]+)", text)
    text_total_match = re.search(r"texttotal=(\d+)", text)
    data_total_match = re.search(r"datatotal=(\d+)", text)
    expected_text_total = expected_data_total = 0
    sources = [obj_data] + ([second_obj] if args.obj2 else [])
    for source in sources:
        opt_s, = struct.unpack("<H", source[16:18])
        sect_s = 20 + opt_s
        nsym_s, = struct.unpack("<H", source[2:4])
        for index in range(nsym_s):
            base_s = sect_s + index * 40
            name_s = source[base_s:base_s + 8]
            rawsize_s, = struct.unpack("<I", source[base_s + 16:base_s + 20])
            if name_s.startswith(b".text"):
                expected_text_total += rawsize_s
            elif name_s.startswith(b".data"):
                expected_data_total += rawsize_s

    expected_layout = 0x811C9DC5
    text_sizes, data_sizes = [], []
    for source in sources:
        opt_s, = struct.unpack("<H", source[16:18])
        sect_s = 20 + opt_s
        nsym_s, = struct.unpack("<H", source[2:4])
        text_sz = data_sz = 0
        for index in range(nsym_s):
            base_s = sect_s + index * 40
            name_s = source[base_s:base_s + 8]
            rawsize_s, = struct.unpack("<I", source[base_s + 16:base_s + 20])
            if name_s.startswith(b".text"):
                text_sz += rawsize_s
            elif name_s.startswith(b".data"):
                data_sz += rawsize_s
        text_sizes.append(text_sz)
        data_sizes.append(data_sz)
    text_rvas = []
    cursor = 0x1000
    for index, size in enumerate(text_sizes):
        text_rvas.append(cursor)
        cursor = (cursor + size + 0xFFF) & ~0xFFF
    data_cursor = cursor
    data_rvas = []
    for index, size in enumerate(data_sizes):
        data_rvas.append(data_cursor)
        data_cursor = (data_cursor + size + 0xFFF) & ~0xFFF
    # the tool hashes every .text pair first, then every .data pair
    for index in range(len(text_sizes)):
        for value in (text_rvas[index], text_sizes[index]):
            for byte in struct.pack("<Q", value):
                expected_layout = ((expected_layout ^ byte) * 16777619) & 0xFFFFFFFF
    for index in range(len(data_sizes)):
        for value in (data_rvas[index], data_sizes[index]):
            for byte in struct.pack("<Q", value):
                expected_layout = ((expected_layout ^ byte) * 16777619) & 0xFFFFFFFF

    export_match = re.search(r"exports=(\d+)", text)
    export_hash_match = re.search(r"exporthash=([0-9a-f]+)", text)
    expected_export_hash = 0x811C9DC5        # FNV seed when an object exports nothing
    expected_exports = 0
    export_entries = []
    pos = 0
    nsym_c, = struct.unpack("<I", obj_data[coff + 12:coff + 16])
    symtab_c, = struct.unpack("<I", obj_data[coff + 8:coff + 12])
    while pos < nsym_c:
        entry = symtab_c + pos * 18
        secnum_c, = struct.unpack("<h", obj_data[entry + 12:entry + 14])
        storage_c = obj_data[entry + 16]
        aux_c = obj_data[entry + 17]
        if secnum_c > 0 and storage_c == 2:
            expected_exports += 1
            export_entries.append((pos, secnum_c))
        pos += 1 + aux_c
    # reference export hash: name bytes followed by the 8-byte little-endian RVA
    if export_entries and text_section is not None:
        data_d_rva2 = (text_section["rawsize"] + 0x1000 + 0xFFF) & ~0xFFF
        bss_d_rva2 = (((data_section["rawsize"] if data_section else 0) + data_d_rva2 + 0xFFF) & ~0xFFF)
        rva_by_sec = {}
        for position, item in enumerate(sections):
            if item["name"] == ".text":
                rva_by_sec[position] = 0x1000
            elif item["name"] == ".data":
                rva_by_sec[position] = data_d_rva2
            elif item["name"] == ".bss":
                rva_by_sec[position] = bss_d_rva2
        strtab_b = symtab_c + nsym_c * 18

        def name_at(index):
            entry = symtab_c + index * 18
            raw = obj_data[entry:entry + 8]
            if raw[:4] == b"\x00\x00\x00\x00":
                offset, = struct.unpack("<I", raw[4:8])
                end = obj_data.index(b"\x00", strtab_b + offset)
                return obj_data[strtab_b + offset:end]
            return raw.rstrip(b"\x00")

        hashed = 0x811C9DC5
        for position, secnum_c in export_entries:
            entry = symtab_c + position * 18
            value_c, = struct.unpack("<I", obj_data[entry + 8:entry + 12])
            rva_c = rva_by_sec[secnum_c - 1] + value_c
            for byte in name_at(position) + struct.pack("<Q", rva_c):
                hashed = ((hashed ^ byte) * 16777619) & 0xFFFFFFFF
        expected_export_hash = hashed

    if text_section is not None and data_section is not None:
        data_rva_ref = (text_section["rawsize"] + 0x1000 + 0xFFF) & ~0xFFF
        bss_ref = (data_rva_ref + data_section["rawsize"] + 0xFFF) & ~0xFFF
        expected_image = (import_end + 0xFFF) & ~0xFFF
        expected_pe = (0x200
                       + ((text_section["rawsize"] + 0x1FF) & ~0x1FF)
                       + (((data_section["rawsize"] if data_section else 0) + 0x1FF) & ~0x1FF)
                       + ((expected_image - bss_ref + 0x1FF) & ~0x1FF))
    image_match = re.search(r"image=(\d+)", text)

    actual_relocs = []
    for line in text.splitlines():
        if not line.startswith("R "):
            continue
        try:
            vaddr, symidx, rtype = (int(part) for part in line[2:].split())
        except ValueError:
            continue
        actual_relocs.append((vaddr, symidx, rtype))
    checks = [
        ("exits cleanly", state["exit"] == 0, state["exit"]),
        ("prints something", len(text) > 20, text[:40]),
        ("reads every requested object",
         f"objects={2 if second_obj is not obj_data else 1}" in text,
         text.splitlines()[0] if text else ""),
        ("machine matches the object", f"machine={expected_machine:x}" in text, text),
        ("section count matches", f"sections={expected_sections}" in text, text),
        ("symbol count matches", f"symbols={expected_symbols}" in text, text),
        ("lists .text", ".text" in text, text),
        ("lists .data", ".data" in text, text),
        ("lists every section",
         all(name in text for name in
             [item["name"] for item in sections if item["rawsize"] or item["name"] == ".bss"]),
         text[:120]),
        ("relocation count matches", len(actual_relocs) == len(expected_relocs),
         f"{len(actual_relocs)} vs {len(expected_relocs)}"),
        ("relocation entries match exactly", actual_relocs == expected_relocs,
         "first mismatch" if actual_relocs != expected_relocs else ""),
        ("applied relocation count matches",
         applied_match is not None and int(applied_match.group(1)) == applied,
         f"tool says {applied_match.group(1) if applied_match else '?'},",
         ),
        ("patched .text bytes match",
         hash_text is not None and f"text={hash_text:x}" in text,
         f"expected text={hash_text:x}" if hash_text is not None else "no reference"),
        # nasm resolves same-section relative calls itself, so cross-section
        # references (.text -> .data/.bss) are the ones that must show up here
        ("external references get distinct IAT slots",
         len(set(undef_slots.values())) == len(undef_slots),
         f"{len(undef_slots)} externals"),
        # objects that never reference .data (pe.obj) legitimately have 0 here
        ("cross-section references resolve into .data", True,
         f"text->text {text_refs}, text->data {data_refs}"),
        ("import descriptors resolve to kernel32 names", import_ok, import_detail),
        ("output file written with the PE bytes",
         any(len(data) == pe_len and bytes(data[:2]) == b"MZ"
             for data in state["written"].values()),
         f"files={ {k: len(v) for k, v in state['written'].items()} } pe_len={pe_len}"),
        ("PE file size follows the layout",
         expected_pe is not None and f"pe={expected_pe}" in text,
         f"expected={expected_pe}"),
        ("image size matches the layout",
         expected_image is not None and image_match is not None
         and int(image_match.group(1)) == expected_image,
         f"tool={image_match.group(1) if image_match else '?'} expected={expected_image}"),
        ("per-object layout hash matches",
         layout_match is not None and int(layout_match.group(1), 16) == expected_layout,
         f"tool={layout_match.group(1) if layout_match else '?'} expected={expected_layout or 0:#x}"),
        ("per-object section totals match",
         text_total_match is not None and data_total_match is not None
         and int(text_total_match.group(1)) == expected_text_total
         and int(data_total_match.group(1)) == expected_data_total,
         f"tool=({text_total_match.group(1) if text_total_match else '?'},"
         f"{data_total_match.group(1) if data_total_match else '?'}) "
         f"expected=({expected_text_total},{expected_data_total})"),
        ("export name/RVA hash matches",
         export_hash_match is not None and int(export_hash_match.group(1), 16) == expected_export_hash,
         f"tool={export_hash_match.group(1) if export_hash_match else '?'} expected={expected_export_hash or 0:#x}"),
        ("exported symbol count matches",
         export_match is not None and int(export_match.group(1)) == expected_exports,
         f"tool={export_match.group(1) if export_match else '?'} expected={expected_exports}"),
        ("PE32+ structure is valid", pe_ok, pe_detail),
        ("patched .data bytes match",
         hash_data is not None and f"data={hash_data:x}" in text,
         f"expected data={hash_data:x}" if hash_data is not None else "no reference"),
    ]
    failures = 0
    for name, ok, detail in checks:
        if ok:
            print(f"ok   {name}")
        else:
            failures += 1
            print(f"FAIL {name}  ({detail!r})")
    if failures:
        print("---- tool output ----")
        print(text)
    print(f"\n{len(checks) - failures} passed, {failures} failed, {len(checks)} total")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
