#!/usr/bin/env python3
"""Unicorn UC_MODE_32 PE32 (Windows x86 32-bit) loader, validator, and emulator.

Validates real PE32 headers (COFF Machine 0x014C, Optional Header Magic 0x010B),
maps all sections at ImageBase, wires 32-bit IAT entries to emulated Win32 APIs
(kernel32.dll + ws2_32.dll), and executes IA-32 + SSE2 machine code.
"""

import os
import struct
import sys
import unicorn as uc
from unicorn import x86_const as x86

STUB_BASE = 0x70000000
STUB_SIZE = 0x00010000
STACK_BASE = 0x01000000
STACK_SIZE = 0x00100000
HEAP_BASE = 0x02000000
HEAP_SIZE = 0x01000000


def parse_pe32(data: bytes) -> dict:
    """Strictly parse and validate a PE32 (x86 32-bit) executable."""
    if len(data) < 0x100 or data[:2] != b"MZ":
        raise ValueError("Not a valid MZ/PE file")
    pe_off = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe_off : pe_off + 4] != b"PE\x00\x00":
        raise ValueError("Missing PE\\0\\0 signature")
    machine, num_sections, _, _, _, opt_size, chars = struct.unpack_from(
        "<HHIIIHH", data, pe_off + 4
    )
    if machine != 0x014C:
        raise ValueError(f"Expected COFF Machine 0x014C (i386), got 0x{machine:04X}")
    opt_off = pe_off + 24
    magic = struct.unpack_from("<H", data, opt_off)[0]
    if magic != 0x010B:
        raise ValueError(f"Expected PE32 Optional Header Magic 0x010B, got 0x{magic:04X}")
    entry_rva = struct.unpack_from("<I", data, opt_off + 16)[0]
    image_base = struct.unpack_from("<I", data, opt_off + 28)[0]
    sec_align, file_align = struct.unpack_from("<II", data, opt_off + 32)
    size_of_image, size_of_headers = struct.unpack_from("<II", data, opt_off + 56)
    subsystem = struct.unpack_from("<H", data, opt_off + 68)[0]
    num_rva = struct.unpack_from("<I", data, opt_off + 92)[0]
    dirs = []
    for i in range(min(num_rva, 16)):
        rva, sz = struct.unpack_from("<II", data, opt_off + 96 + i * 8)
        dirs.append((rva, sz))

    sec_off = opt_off + opt_size
    sections = []
    # The real PE image loader requires adjacent, aligned virtual sections.
    next_rva = (size_of_headers + sec_align - 1) // sec_align * sec_align
    for i in range(num_sections):
        raw_name = data[sec_off + i * 40 : sec_off + i * 40 + 8]
        name = raw_name.split(b"\x00", 1)[0].decode("ascii", errors="replace")
        vsize, vaddr, rsize, rptr = struct.unpack_from("<IIII", data, sec_off + i * 40 + 8)
        s_chars = struct.unpack_from("<I", data, sec_off + i * 40 + 36)[0]
        if vaddr != next_rva:
            raise ValueError(f"{name}: RVA 0x{vaddr:x} is not adjacent to previous section (expected 0x{next_rva:x})")
        next_rva = vaddr + (max(vsize, rsize) + sec_align - 1) // sec_align * sec_align
        sections.append({
            "name": name,
            "vsize": vsize,
            "vaddr": vaddr,
            "rsize": rsize,
            "rptr": rptr,
            "chars": s_chars,
        })

    if next_rva != size_of_image:
        raise ValueError(f"SizeOfImage 0x{size_of_image:x} != end of sections 0x{next_rva:x}")

    return {
        "machine": machine,
        "magic": magic,
        "characteristics": chars,
        "entry_rva": entry_rva,
        "image_base": image_base,
        "sec_align": sec_align,
        "file_align": file_align,
        "size_of_image": size_of_image,
        "size_of_headers": size_of_headers,
        "subsystem": subsystem,
        "dirs": dirs,
        "sections": sections,
    }


def _read_cstr(mu: uc.Uc, addr: int, max_len: int = 4096) -> bytes:
    if addr == 0:
        return b""
    out = bytearray()
    for i in range(max_len):
        b = mu.mem_read(addr + i, 1)[0]
        if b == 0:
            break
        out.append(b)
    return bytes(out)


def run_pe32(
    pe_path: str,
    args=None,
    stdin_data: bytes = b"",
    max_insns: int = 50_000_000,
    cwd: str = None,
) -> dict:
    """Load and execute a PE32 executable under Unicorn UC_MODE_32."""
    with open(pe_path, "rb") as fh:
        data = fh.read()
    info = parse_pe32(data)
    image_base = info["image_base"]
    img_size = ((info["size_of_image"] + 0xFFF) // 0x1000) * 0x1000
    img_size = max(img_size, 0x10000)

    mu = uc.Uc(uc.UC_ARCH_X86, uc.UC_MODE_32)
    mu.mem_map(image_base, img_size)
    mu.mem_map(STACK_BASE, STACK_SIZE)
    mu.mem_map(HEAP_BASE, HEAP_SIZE)
    mu.mem_map(STUB_BASE, STUB_SIZE)

    # Copy headers + sections
    hdr_len = min(len(data), info["size_of_headers"])
    mu.mem_write(image_base, data[:hdr_len])
    for sec in info["sections"]:
        raw = data[sec["rptr"] : sec["rptr"] + sec["rsize"]]
        if raw:
            mu.mem_write(image_base + sec["vaddr"], raw)

    # Resolve 32-bit Import Directory and bind IAT entries to stub addresses
    stub_map = {}
    next_stub = STUB_BASE + 0x10
    if len(info["dirs"]) > 1 and info["dirs"][1][0] != 0:
        imp_rva = info["dirs"][1][0]
        idx = 0
        while True:
            desc_addr = image_base + imp_rva + idx * 20
            ilt_rva, _, _, name_rva, iat_rva = struct.unpack(
                "<IIIII", mu.mem_read(desc_addr, 20)
            )
            if ilt_rva == 0 and name_rva == 0 and iat_rva == 0:
                break
            dll_name = _read_cstr(mu, image_base + name_rva).decode("ascii", "replace").lower()
            thunk_rva = ilt_rva if ilt_rva != 0 else iat_rva
            t = 0
            while True:
                entry = struct.unpack("<I", mu.mem_read(image_base + thunk_rva + t * 4, 4))[0]
                if entry == 0:
                    break
                if entry & 0x80000000:
                    fn_name = f"ord_{entry & 0xFFFF}"
                else:
                    fn_name = _read_cstr(mu, image_base + entry + 2).decode("ascii", "replace")
                stub_addr = next_stub
                next_stub += 0x10
                # Write a single `nop` + `ret` placeholder; hook intercepts before execution
                mu.mem_write(stub_addr, b"\x90\xc3")
                mu.mem_write(image_base + iat_rva + t * 4, struct.pack("<I", stub_addr))
                stub_map[stub_addr] = (dll_name, fn_name)
                t += 1
            idx += 1

    # Prepare command line in heap
    cmdline_str = pe_path
    if args:
        cmdline_str += " " + " ".join(args)
    cmdline_addr = HEAP_BASE + 0x100
    mu.mem_write(cmdline_addr, cmdline_str.encode("utf-8") + b"\x00")

    state = {
        "stdout": bytearray(),
        "stderr": bytearray(),
        "stdin": stdin_data,
        "stdin_pos": 0,
        "exit_code": 0,
        "exited": False,
        "heap_ptr": HEAP_BASE + 0x2000,
        "files": {},
        "next_fd": 100,
        "ticks": 1000,
        "cwd": cwd or os.getcwd(),
    }

    def pop_args(n: int):
        esp = mu.reg_read(x86.UC_X86_REG_ESP)
        ret_addr = struct.unpack("<I", mu.mem_read(esp, 4))[0]
        vals = [struct.unpack("<I", mu.mem_read(esp + 4 + i * 4, 4))[0] for i in range(n)]
        return esp, ret_addr, vals

    def stdcall_ret(ret_addr: int, n_args: int, eax_val: int, edx_val: int = None):
        esp = mu.reg_read(x86.UC_X86_REG_ESP)
        mu.reg_write(x86.UC_X86_REG_EAX, eax_val & 0xFFFFFFFF)
        if edx_val is not None:
            mu.reg_write(x86.UC_X86_REG_EDX, edx_val & 0xFFFFFFFF)
        mu.reg_write(x86.UC_X86_REG_ESP, esp + 4 + n_args * 4)
        mu.reg_write(x86.UC_X86_REG_EIP, ret_addr)

    def hook_code(mu_inst, address, size, user_data):
        if address not in stub_map:
            return
        dll, fn = stub_map[address]
        if fn == "ExitProcess":
            _, _, (code,) = pop_args(1)
            state["exit_code"] = code
            state["exited"] = True
            mu_inst.emu_stop()
        elif fn == "GetStdHandle":
            _, ret, (which,) = pop_args(1)
            which_s = struct.unpack("<i", struct.pack("<I", which))[0]
            if which_s == -10:
                stdcall_ret(ret, 1, 10)
            elif which_s == -11:
                stdcall_ret(ret, 1, 11)
            elif which_s == -12:
                stdcall_ret(ret, 1, 12)
            else:
                stdcall_ret(ret, 1, 0xFFFFFFFF)
        elif fn == "WriteFile":
            _, ret, (hfile, buf, nbytes, written_ptr, _ovl) = pop_args(5)
            raw = bytes(mu_inst.mem_read(buf, nbytes))
            if hfile == 11:
                state["stdout"].extend(raw)
            elif hfile == 12:
                state["stderr"].extend(raw)
            elif hfile in state["files"]:
                state["files"][hfile].write(raw)
            if written_ptr:
                mu_inst.mem_write(written_ptr, struct.pack("<I", len(raw)))
            stdcall_ret(ret, 5, 1)
        elif fn == "ReadFile":
            _, ret, (hfile, buf, nbytes, read_ptr, _ovl) = pop_args(5)
            if hfile == 10:
                pos = state["stdin_pos"]
                chunk = state["stdin"][pos : pos + nbytes]
                state["stdin_pos"] = pos + len(chunk)
            elif hfile in state["files"]:
                chunk = state["files"][hfile].read(nbytes)
            else:
                chunk = b""
            if chunk:
                mu_inst.mem_write(buf, chunk)
            if read_ptr:
                mu_inst.mem_write(read_ptr, struct.pack("<I", len(chunk)))
            stdcall_ret(ret, 5, 1)
        elif fn == "CreateFileA":
            _, ret, (name_ptr, access, _share, _sec, disp, _flags, _tmpl) = pop_args(7)
            fname = _read_cstr(mu_inst, name_ptr).decode("utf-8", "replace")
            fpath = fname if os.path.isabs(fname) else os.path.join(state["cwd"], fname)
            try:
                mode = "wb" if (access & 0x40000000) else "rb"
                fh = open(fpath, mode)
                fd = state["next_fd"]
                state["next_fd"] += 1
                state["files"][fd] = fh
                stdcall_ret(ret, 7, fd)
            except OSError:
                stdcall_ret(ret, 7, 0xFFFFFFFF)
        elif fn == "CloseHandle":
            _, ret, (hfile,) = pop_args(1)
            if hfile in state["files"]:
                state["files"][hfile].close()
                del state["files"][hfile]
            stdcall_ret(ret, 1, 1)
        elif fn == "VirtualAlloc":
            _, ret, (_addr, sz, _alloc_type, _prot) = pop_args(4)
            sz_aligned = max(0x1000, ((sz + 0xFFF) // 0x1000) * 0x1000)
            ptr = state["heap_ptr"]
            state["heap_ptr"] += sz_aligned
            if state["heap_ptr"] <= HEAP_BASE + HEAP_SIZE:
                stdcall_ret(ret, 4, ptr)
            else:
                stdcall_ret(ret, 4, 0)
        elif fn == "VirtualFree":
            _, ret, _ = pop_args(3)
            stdcall_ret(ret, 3, 1)
        elif fn == "GetProcessHeap":
            _, ret, _ = pop_args(0)
            stdcall_ret(ret, 0, 0x55550000)
        elif fn == "HeapAlloc":
            _, ret, (_heap, _flags, sz) = pop_args(3)
            sz_aligned = max(16, ((sz + 15) // 16) * 16)
            ptr = state["heap_ptr"]
            state["heap_ptr"] += sz_aligned
            stdcall_ret(ret, 3, ptr)
        elif fn == "HeapFree":
            _, ret, _ = pop_args(3)
            stdcall_ret(ret, 3, 1)
        elif fn == "GetCommandLineA":
            _, ret, _ = pop_args(0)
            stdcall_ret(ret, 0, cmdline_addr)
        elif fn == "GetTickCount64":
            _, ret, _ = pop_args(0)
            state["ticks"] += 1
            stdcall_ret(ret, 0, state["ticks"], 0)
        elif fn == "LoadLibraryA":
            _, ret, (name_ptr,) = pop_args(1)
            _ = _read_cstr(mu_inst, name_ptr)
            stdcall_ret(ret, 1, 0x77000000)
        elif fn == "GetProcAddress":
            _, ret, (_mod, name_ptr) = pop_args(2)
            sym = _read_cstr(mu_inst, name_ptr).decode("ascii", "replace")
            # Return existing stub if already bound
            for saddr, (_d, sfn) in stub_map.items():
                if sfn == sym:
                    stdcall_ret(ret, 2, saddr)
                    return
            stdcall_ret(ret, 2, 0)
        elif fn == "WSAStartup":
            _, ret, _ = pop_args(2)
            stdcall_ret(ret, 2, 0)
        else:
            raise RuntimeError(f"Unimplemented Win32 API stub: {dll}!{fn}")

    mu.hook_add(uc.UC_HOOK_CODE, hook_code, begin=STUB_BASE, end=STUB_BASE + STUB_SIZE)

    # Set initial ESP (16-byte aligned, with sentinel return address)
    init_esp = STACK_BASE + STACK_SIZE - 0x1000
    mu.reg_write(x86.UC_X86_REG_ESP, init_esp)
    mu.reg_write(x86.UC_X86_REG_EBP, init_esp)
    # Enable SSE/SSE2 in CR0/CR4 if needed (Unicorn enables SSE by default in 32-bit mode)

    entry_va = image_base + info["entry_rva"]
    mu.emu_start(entry_va, 0, count=max_insns)

    for fh in list(state["files"].values()):
        fh.close()

    return {
        "info": info,
        "exit_code": state["exit_code"],
        "exited": state["exited"],
        "stdout": state["stdout"].decode("utf-8", errors="replace"),
        "stderr": state["stderr"].decode("utf-8", errors="replace"),
    }


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print("usage: run_win32.py <file.exe> [args...]", file=sys.stderr)
        sys.exit(2)
    res = run_pe32(sys.argv[1], args=sys.argv[2:])
    sys.stdout.write(res["stdout"])
    if res["stderr"]:
        sys.stderr.write(res["stderr"])
    sys.exit(res["exit_code"])
