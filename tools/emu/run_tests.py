#!/usr/bin/env python3
"""Host-side integration runner for the Void compiler.

Two stages, both executed with Unicorn (QEMU's CPU core), so the real x86-64
code that the compiler emits is what gets tested -- no Windows host needed.

  stage 1  run the flattened compiler image (tools/emu/build_flat.py output) on
           a Linux syscall ABI to produce [code_len][import_offset][machine code]
  stage 2  load that machine code, bind the PE import slots to host stubs for
           printf/getchar/exit, and execute the program's entry point

Fixtures live in compiler/tests/e2e: NAME.void plus NAME.expected.

Usage:
    python3 tools/emu/run_tests.py [--nasm /path/to/nasm] [pattern]
"""

import argparse
import os
import re
import struct
import subprocess
import sys
import tempfile

from unicorn import Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_CODE, UC_HOOK_INSN
from unicorn.x86_const import (
    UC_X86_INS_SYSCALL,
    UC_X86_REG_RAX,
    UC_X86_REG_RDI,
    UC_X86_REG_RSI,
    UC_X86_REG_RDX,
    UC_X86_REG_RCX,
    UC_X86_REG_R10,
    UC_X86_REG_R8,
    UC_X86_REG_R9,
    UC_X86_REG_RIP,
    UC_X86_REG_RSP,
)

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
# A fixed shared directory lets concurrent gate runs clobber each other's image
# (nasm then reads a half-written .asm).  Default to a per-process directory and
# allow an explicit override for tooling that wants to share one build.
WORK_DIR = os.environ.get("VOID_EMU_WORKDIR") or os.path.join(
    tempfile.gettempdir(), "void_e2e")
FIXTURE_DIR = os.path.join(REPO_ROOT, "compiler", "tests", "e2e")

PAUSE_PROMPT = "Press any key to exit . . ."

IMAGE_BASE = 0x0
IMAGE_SIZE = 16 * 1024 * 1024
STACK_BASE = 0x10000000
STACK_SIZE = 1024 * 1024
CODE_BASE = 0x140001000
STUB_BASE = 0x60000000
STDIN_HANDLE = 0x300
CMDLINE_BUFFER = 0x68000000
CMDLINE_TEXT = b'app.exe alpha beta gamma'
# PE import slot order produced by write_import_block. The emitted program imports
# only Windows kernel entry points -- there is no C runtime in the image.
IMPORT_NAMES = [
    "GetStdHandle", "WriteFile", "ExitProcess",
    "CreateFileA", "ReadFile", "GetFileSize", "CloseHandle", "GetCommandLineA",
    "LoadLibraryA", "GetProcAddress",
]

# write_import_block layout: 2 descriptors (40) + ILT (N+1) * 8 -> IAT offset
IAT_ENTRY_OFFSET = 40 + (len(IMPORT_NAMES) + 1) * 8



def read_qword(uc, addr):
    return int.from_bytes(uc.mem_read(addr, 8), "little")


def write_qword(uc, addr, value):
    uc.mem_write(addr, int(value & 0xFFFFFFFFFFFFFFFF).to_bytes(8, "little"))


def read_vec_bytes(uc, handle):
    cap = read_qword(uc, handle)
    length = read_qword(uc, handle + 8)
    data = read_qword(uc, handle + 16)
    out = bytearray()
    for i in range(length):
        out.append(read_qword(uc, data + 8 * i) & 0xFF)
    return bytes(out)


def write_vec_bytes(uc, handle, payload):
    data = read_qword(uc, handle + 16)
    for i, b in enumerate(payload):
        write_qword(uc, data + 8 * i, b)

def read_cstr(uc, addr, limit=512):
    data = uc.mem_read(addr, limit)
    for index, byte in enumerate(data):
        if byte == 0:
            return bytes(data[:index])
    return bytes(data)


def round_up(value, alignment=0x1000):
    return (value + alignment - 1) // alignment * alignment


# --------------------------------------------------------------------------- #
# stage 1: compile
# --------------------------------------------------------------------------- #

LAST_PE = None

_IMPORT_RE = re.compile(
    r'^\s*import\s+(?:"([^"]+)"|([A-Za-z_][A-Za-z0-9_.]*))(?:\s+as\s+[A-Za-z_][A-Za-z0-9_]*)?\s*$'
)


def resolve_imports(source_bytes, base_dir=None, _seen=None, _stack=None):
    """Expand `import std.*` and `import "path.void"` directives once."""
    if b"import" not in source_bytes:
        return source_bytes
    if _seen is None:
        _seen = set()
    if _stack is None:
        _stack = set()
    repo_root = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    stdlib_root = os.path.join(repo_root, "stdlib")
    lines = source_bytes.decode("utf-8", errors="replace").splitlines(keepends=True)
    prefixes = []
    for line in lines:
        m = _IMPORT_RE.match(line)
        if not m:
            continue
        quoted, dotted = m.group(1), m.group(2)
        candidates = []
        if quoted:
            if base_dir:
                candidates.append(os.path.join(base_dir, quoted))
            candidates.append(os.path.join(repo_root, quoted))
            candidates.append(os.path.join(stdlib_root, quoted))
        elif dotted:
            if dotted == "std.thread":
                dotted = "std.thread_win"
            elif dotted == "std.net":
                dotted = "std.net_win"
            rel = dotted.replace(".", os.sep) + ".void"
            candidates.append(os.path.join(stdlib_root, rel))
            if base_dir:
                candidates.append(os.path.join(base_dir, rel))
            candidates.append(os.path.join(repo_root, rel))
        target = next((p for p in candidates if os.path.isfile(p)), None)
        if target:
            canon = os.path.realpath(target)
            if canon in _stack:
                prefixes.append(b"__circular_import\n")
                continue
            if canon not in _seen:
                _seen.add(canon)
                _stack.add(canon)
                with open(canon, "rb") as fh:
                    mod_src = fh.read()
                mod_src = resolve_imports(mod_src, os.path.dirname(canon), _seen, _stack)
                _stack.discard(canon)
                if quoted:
                    prefixes.append(b"__mod_enter\n" + mod_src + b"\n__mod_exit\n")
                else:
                    prefixes.append(mod_src + b"\n")
    if not prefixes:
        return source_bytes
    return b"".join(prefixes) + source_bytes


_IMAGE_CACHE = None


def load_flat_image():
    """Read the flat compiler image once per process.

    A suite can run hundreds of compilations; re-reading the file every time
    means a concurrent rebuild (another gate run, an editor save triggering a
    rebuild) can be observed half-written, which surfaces as a random
    UC_ERR_FETCH_UNMAPPED inside the compiler.  Caching keeps one consistent
    snapshot for the whole process.
    """
    global _IMAGE_CACHE
    if _IMAGE_CACHE is None:
        with open(os.path.join(WORK_DIR, "voidc_flat.bin"), "rb") as handle:
            _IMAGE_CACHE = handle.read()
    return _IMAGE_CACHE


def run_compiler(source_bytes, entry_addr, base_dir=None, *, legacy=False):
    if legacy:
        source_bytes = b"// @void03\n" + source_bytes
    source_bytes = resolve_imports(source_bytes, base_dir=base_dir)
    image = load_flat_image()

    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    uc.mem_map(IMAGE_BASE, IMAGE_SIZE)
    uc.mem_write(IMAGE_BASE, image)
    uc.mem_map(STACK_BASE, STACK_SIZE)
    uc.reg_write(UC_X86_REG_RSP, STACK_BASE + STACK_SIZE - 0x100)

    opened = {}
    handles = {}
    state = {"exit": None, "stdout": b""}

    def alloc_fd():
        return 0x100 + len(opened)

    def hook(uc_ref, user_data):
        num = uc_ref.reg_read(UC_X86_REG_RAX)
        if num == 0:  # read(fd, buf, count)
            fd = uc_ref.reg_read(UC_X86_REG_RDI)
            buf = uc_ref.reg_read(UC_X86_REG_RSI)
            count = uc_ref.reg_read(UC_X86_REG_RDX)
            handle_info = handles.get(fd)
            if handle_info is None:
                uc_ref.reg_write(UC_X86_REG_RAX, 0xFFFFFFFFFFFFFFFF)
                return
            data = bytes(handle_info["data"][handle_info["pos"]:handle_info["pos"] + count])
            handle_info["pos"] += len(data)
            if data:
                uc_ref.mem_write(buf, data)
            uc_ref.reg_write(UC_X86_REG_RAX, len(data))
        elif num == 1:  # write(fd, buf, count)
            fd = uc_ref.reg_read(UC_X86_REG_RDI)
            buf = uc_ref.reg_read(UC_X86_REG_RSI)
            count = uc_ref.reg_read(UC_X86_REG_RDX)
            data = bytes(uc_ref.mem_read(buf, count))
            if fd == 1:
                state["stdout"] += data
            else:
                handle_info = handles.get(fd)
                if handle_info is not None:
                    handle_info["data"] += data
            uc_ref.reg_write(UC_X86_REG_RAX, count)
        elif num == 2:  # open(path, flags, mode)
            path = read_cstr(uc_ref, uc_ref.reg_read(UC_X86_REG_RDI)).decode()
            flags = uc_ref.reg_read(UC_X86_REG_RSI)
            fd = alloc_fd()
            writeable = bool(flags & 0x241)
            if path.endswith("input.void"):
                data = bytearray(source_bytes)
            else:
                data = bytearray()
            handles[fd] = {"data": data, "pos": 0, "path": path, "writeable": writeable}
            opened[path] = fd
            uc_ref.reg_write(UC_X86_REG_RAX, fd)
        elif num == 3:  # close
            uc_ref.reg_write(UC_X86_REG_RAX, 0)
        elif num in (5, 60, 231):  # fstat / exit / exit_group
            if num == 5:
                uc_ref.reg_write(UC_X86_REG_RAX, 0)
            else:
                state["exit"] = uc_ref.reg_read(UC_X86_REG_RDI)
                uc_ref.emu_stop()
        else:
            uc_ref.reg_write(UC_X86_REG_RAX, 0)

    uc.hook_add(UC_HOOK_INSN, hook, None, 1, 0, UC_X86_INS_SYSCALL)
    try:
        uc.emu_start(entry_addr, 0xFFFFFFFFFFFFFFFF, count=200_000_000)
    except Exception as error:  # noqa: BLE001 - surface emulator faults verbatim
        raise RuntimeError(f"compiler emulation fault: {error}")

    global LAST_PE
    pe_fd = opened.get("/tmp/void_e2e/voidc_pe.bin")
    if pe_fd is not None:
        pe_handle = handles.get(pe_fd)
        if pe_handle is not None and pe_handle["data"]:
            LAST_PE = bytes(pe_handle["data"])

    manifest_fd = opened.get("/tmp/void_e2e/code.bin")
    if manifest_fd is None:
        return None, state
    manifest = bytes(handles[manifest_fd]["data"])
    return manifest, state


# --------------------------------------------------------------------------- #
# stage 2: run generated machine code
# --------------------------------------------------------------------------- #

def run_generated(manifest, stdin_data=b"", instruction_limit=100_000_000, vfs=None):
    code_len, import_offset, code_end = struct.unpack("<QQQ", manifest[:24])
    code = manifest[152:152 + code_len]

    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    # Honor the virtual section size from the compiler's PE, including zero fill.
    virtual_size = len(code)
    if LAST_PE:
        pe = LAST_PE[8:]
        peoff, = struct.unpack_from("<I", pe, 60)
        opt_size, = struct.unpack_from("<H", pe, peoff+20)
        virtual_size, = struct.unpack_from("<I", pe, peoff+24+opt_size+8)
    uc.mem_map(CODE_BASE, round_up(max(len(code), virtual_size)) + 0x1000)
    uc.mem_write(CODE_BASE, code)

    # stubs: one 16-byte slot per import.
    stubs = bytearray(0x100)
    stubs[0x00] = 0xC3                                  # GetStdHandle (hooked, sets RAX)
    stubs[0x10] = 0xC3                                  # WriteFile (hooked)
    stubs[0x20] = 0xF4                                  # ExitProcess (hooked)
    stubs[0x30] = 0xC3                                  # CreateFileA (hooked, sets RAX)
    stubs[0x40] = 0xC3                                  # ReadFile (hooked, sets RAX)
    stubs[0x50] = 0xC3                                  # GetFileSize (hooked, sets RAX)
    stubs[0x60] = 0xC3
    stubs[0x70] = 0xC3                                  # GetCommandLineA (hooked, sets RAX)
    stubs[0x80] = 0xC3                                  # LoadLibraryA (hooked, sets RAX)
    stubs[0x90] = 0xC3                                  # GetProcAddress (hooked, sets RAX)
    uc.mem_map(STUB_BASE, 0x1000)
    uc.mem_write(STUB_BASE, bytes(stubs))
    uc.mem_map(CMDLINE_BUFFER, 0x10000)

    stub_map = {
        "GetStdHandle": STUB_BASE + 0x00,
        "WriteFile": STUB_BASE + 0x10,
        "ExitProcess": STUB_BASE + 0x20,
        "CreateFileA": STUB_BASE + 0x30,
        "ReadFile": STUB_BASE + 0x40,
        "GetFileSize": STUB_BASE + 0x50,
        "CloseHandle": STUB_BASE + 0x60,
        "GetCommandLineA": STUB_BASE + 0x70,
        "LoadLibraryA": STUB_BASE + 0x80,
        "GetProcAddress": STUB_BASE + 0x90,
    }
    iat_base = CODE_BASE + import_offset + IAT_ENTRY_OFFSET
    for index, name in enumerate(IMPORT_NAMES):
        uc.mem_write(iat_base + index * 8, struct.pack("<Q", stub_map[name]))

    uc.mem_map(STACK_BASE, STACK_SIZE)
    uc.reg_write(UC_X86_REG_RSP, STACK_BASE + STACK_SIZE - 0x100)

    state = {"stdout": [], "exit": None}

    # ---- virtual filesystem for the file-IO stubs ----
    virtual_files = vfs if vfs is not None else {"/test.txt": b"hello from a file\n" * 3}
    stdin_state = {"data": stdin_data, "pos": 0}
    open_handles = {}
    next_handle = [0x200]

    def on_createfile(uc_ref, address, size, user_data):
        path = read_cstr(uc_ref, uc_ref.reg_read(UC_X86_REG_RCX)).decode("utf-8", "replace")
        rsp = uc_ref.reg_read(UC_X86_REG_RSP)
        disposition = struct.unpack("<Q", bytes(uc_ref.mem_read(rsp + 40, 8)))[0]
        if disposition == 2:  # CREATE_ALWAYS: create or truncate
            content = b""
            virtual_files[path] = content
        else:
            content = virtual_files.get(path)
            if content is None:
                uc_ref.reg_write(UC_X86_REG_RAX, 0xFFFFFFFFFFFFFFFF)
                return True
        handle = next_handle[0]
        next_handle[0] += 1
        open_handles[handle] = {"path": path, "data": content, "pos": 0}
        uc_ref.reg_write(UC_X86_REG_RAX, handle)
        return True

    def on_getfilesize(uc_ref, address, size, user_data):
        handle = uc_ref.reg_read(UC_X86_REG_RCX)
        entry = open_handles.get(handle)
        uc_ref.reg_write(UC_X86_REG_RAX, len(entry["data"]) if entry else 0)
        return True

    def on_readfile(uc_ref, address, size, user_data):
        handle = uc_ref.reg_read(UC_X86_REG_RCX)
        if handle == STDIN_HANDLE:
            buffer = uc_ref.reg_read(UC_X86_REG_RDX)
            count = uc_ref.reg_read(UC_X86_REG_R8)
            chunk = stdin_state["data"][stdin_state["pos"]:stdin_state["pos"] + count]
            stdin_state["pos"] += len(chunk)
            if chunk:
                uc_ref.mem_write(buffer, chunk)
            read_ptr = uc_ref.reg_read(UC_X86_REG_R9)
            if read_ptr:
                uc_ref.mem_write(read_ptr, struct.pack("<I", len(chunk)))
            uc_ref.reg_write(UC_X86_REG_RAX, 1 if chunk else 0)
            return True
        buffer = uc_ref.reg_read(UC_X86_REG_RDX)
        count = uc_ref.reg_read(UC_X86_REG_R8)
        read_ptr = uc_ref.reg_read(UC_X86_REG_R9)
        entry = open_handles.get(handle)
        if entry is None:
            uc_ref.reg_write(UC_X86_REG_RAX, 0)
            return True
        chunk = entry["data"][entry["pos"]:entry["pos"] + count]
        entry["pos"] += len(chunk)
        if chunk:
            uc_ref.mem_write(buffer, chunk)
        if read_ptr:
            uc_ref.mem_write(read_ptr, struct.pack("<I", len(chunk)))
        uc_ref.reg_write(UC_X86_REG_RAX, 1)
        return True

    def on_closehandle(uc_ref, address, size, user_data):
        open_handles.pop(uc_ref.reg_read(UC_X86_REG_RCX), None)
        uc_ref.reg_write(UC_X86_REG_RAX, 1)
        return True

    def on_getstdhandle(uc_ref, address, size, user_data):
        want = uc_ref.reg_read(UC_X86_REG_RCX) & 0xFFFFFFFF
        uc_ref.reg_write(UC_X86_REG_RAX, STDIN_HANDLE if want == 0xFFFFFFF6 else 1)
        return True

    def on_cmdline(uc_ref, address, size, user_data):
        uc_ref.mem_write(CMDLINE_BUFFER, CMDLINE_TEXT + b"\x00")
        uc_ref.reg_write(UC_X86_REG_RAX, CMDLINE_BUFFER)
        return True

    def on_writefile(uc_ref, address, size, user_data):
        handle = uc_ref.reg_read(UC_X86_REG_RCX)
        if handle in open_handles:
            entry = open_handles[handle]
            chunk = bytes(uc_ref.mem_read(uc_ref.reg_read(UC_X86_REG_RDX),
                                          uc_ref.reg_read(UC_X86_REG_R8)))
            entry["data"] = entry["data"] + chunk
            virtual_files[entry["path"]] = entry["data"]
            written = uc_ref.reg_read(UC_X86_REG_R9)
            if written:
                uc_ref.mem_write(written, struct.pack("<I", len(chunk)))
            uc_ref.reg_write(UC_X86_REG_RAX, 1)
            return True
        buf = uc_ref.reg_read(UC_X86_REG_RDX)
        length = uc_ref.reg_read(UC_X86_REG_R8)
        written_ptr = uc_ref.reg_read(UC_X86_REG_R9)
        data = bytes(uc_ref.mem_read(buf, length)) if length else b""
        state["stdout"].append(data)
        if written_ptr:
            uc_ref.mem_write(written_ptr, struct.pack("<Q", length))
        uc_ref.reg_write(UC_X86_REG_RAX, 1)      # non-zero == success
        return True                              # then the stub's `ret` runs

    def on_exitprocess(uc_ref, address, size, user_data):
        state["exit"] = uc_ref.reg_read(UC_X86_REG_RCX) & 0xFFFFFFFF
        uc_ref.emu_stop()
        return True

    # ---- Dynamic DLL loader stubs (LoadLibraryA / GetProcAddress) ----
    import socket as _py_socket
    loaded_dlls = {}
    proc_stubs = {}
    next_dll_handle = [0x70000000]
    next_proc_addr = [STUB_BASE + 0x200]
    net_sockets = {}
    next_sock_id = [1]
    net_buf_addr = [CMDLINE_BUFFER + 0x1000]

    def alloc_emu_cstr(uc_ref, data_bytes):
        addr = net_buf_addr[0]
        raw = data_bytes + b"\x00"
        uc_ref.mem_write(addr, raw)
        net_buf_addr[0] += (len(raw) + 15) & ~15
        return addr

    def on_loadlibrary(uc_ref, address, size, user_data):
        dll_name = read_cstr(uc_ref, uc_ref.reg_read(UC_X86_REG_RCX)).decode("utf-8", "replace")
        h = next_dll_handle[0]
        next_dll_handle[0] += 0x1000
        loaded_dlls[h] = dll_name.lower()
        uc_ref.reg_write(UC_X86_REG_RAX, h)
        return True

    def on_dll_proc(uc_ref, address, size, user_data):
        dll_name, proc_name = proc_stubs[address]
        rcx = uc_ref.reg_read(UC_X86_REG_RCX)
        rdx = uc_ref.reg_read(UC_X86_REG_RDX)
        r8 = uc_ref.reg_read(UC_X86_REG_R8)
        r9 = uc_ref.reg_read(UC_X86_REG_R9)
        if proc_name in ("MessageBox", "MessageBoxA"):
            text = read_cstr(uc_ref, rdx).decode("utf-8", "replace")
            title = read_cstr(uc_ref, r8).decode("utf-8", "replace")
            state["stdout"].append(f"[MessageBox:{title}] {text}\n".encode("utf-8"))
            uc_ref.reg_write(UC_X86_REG_RAX, 1)  # IDOK
        elif proc_name == "getpid":
            uc_ref.reg_write(UC_X86_REG_RAX, os.getpid())
        elif proc_name == "GetTickCount":
            uc_ref.reg_write(UC_X86_REG_RAX, 123456)
        elif proc_name == "htonl":
            uc_ref.reg_write(UC_X86_REG_RAX, _py_socket.htonl(rcx & 0xFFFFFFFF))
        elif proc_name == "ntohl":
            uc_ref.reg_write(UC_X86_REG_RAX, _py_socket.ntohl(rcx & 0xFFFFFFFF))
        elif proc_name == "tcp_listen":
            s = _py_socket.socket(_py_socket.AF_INET, _py_socket.SOCK_STREAM)
            s.setsockopt(_py_socket.SOL_SOCKET, _py_socket.SO_REUSEADDR, 1)
            s.bind(("127.0.0.1", int(rcx)))
            s.listen(8)
            s.settimeout(2.0)
            sid = next_sock_id[0]; next_sock_id[0] += 1
            net_sockets[sid] = s
            uc_ref.reg_write(UC_X86_REG_RAX, sid)
        elif proc_name == "tcp_port":
            s = net_sockets.get(int(rcx))
            uc_ref.reg_write(UC_X86_REG_RAX, s.getsockname()[1] if s else 0)
        elif proc_name == "tcp_accept":
            s = net_sockets.get(int(rcx))
            if s:
                conn, _ = s.accept()
                conn.settimeout(2.0)
                cid = next_sock_id[0]; next_sock_id[0] += 1
                net_sockets[cid] = conn
                uc_ref.reg_write(UC_X86_REG_RAX, cid)
            else:
                uc_ref.reg_write(UC_X86_REG_RAX, 0)
        elif proc_name == "tcp_connect":
            host = read_cstr(uc_ref, rcx).decode("utf-8", "replace")
            port = int(rdx)
            s = _py_socket.create_connection((host, port), timeout=2.0)
            s.settimeout(2.0)
            sid = next_sock_id[0]; next_sock_id[0] += 1
            net_sockets[sid] = s
            uc_ref.reg_write(UC_X86_REG_RAX, sid)
        elif proc_name == "tcp_send":
            s = net_sockets.get(int(rcx))
            payload = read_cstr(uc_ref, rdx)
            if s:
                s.sendall(payload)
                uc_ref.reg_write(UC_X86_REG_RAX, len(payload))
            else:
                uc_ref.reg_write(UC_X86_REG_RAX, 0)
        elif proc_name == "tcp_recv":
            s = net_sockets.get(int(rcx))
            n = int(rdx) if rdx else 4096
            data = s.recv(n) if s else b""
            uc_ref.reg_write(UC_X86_REG_RAX, alloc_emu_cstr(uc_ref, data))
        elif proc_name == "tcp_send_vec":
            s = net_sockets.get(int(rcx))
            payload = read_vec_bytes(uc_ref, int(rdx))
            if s:
                s.sendall(payload)
                uc_ref.reg_write(UC_X86_REG_RAX, len(payload))
            else:
                uc_ref.reg_write(UC_X86_REG_RAX, 0)
        elif proc_name == "tcp_recv_vec":
            s = net_sockets.get(int(rcx))
            handle = int(rdx)
            limit = int(r8) if r8 else 4096
            data = s.recv(limit) if s else b""
            write_vec_bytes(uc_ref, handle, data)
            uc_ref.reg_write(UC_X86_REG_RAX, len(data))
        elif proc_name == "tcp_close":
            s = net_sockets.pop(int(rcx), None)
            if s:
                s.close()
            uc_ref.reg_write(UC_X86_REG_RAX, 0)
        else:
            uc_ref.reg_write(UC_X86_REG_RAX, 0)
        return True

    def on_getprocaddress(uc_ref, address, size, user_data):
        h = uc_ref.reg_read(UC_X86_REG_RCX)
        proc_name = read_cstr(uc_ref, uc_ref.reg_read(UC_X86_REG_RDX)).decode("utf-8", "replace")
        dll_name = loaded_dlls.get(h, "")
        addr = next_proc_addr[0]
        next_proc_addr[0] += 0x10
        uc_ref.mem_write(addr, b"\xC3")
        proc_stubs[addr] = (dll_name, proc_name)
        uc_ref.hook_add(UC_HOOK_CODE, on_dll_proc, None, addr, addr)
        uc_ref.reg_write(UC_X86_REG_RAX, addr)
        return True

    uc.hook_add(UC_HOOK_CODE, on_createfile, None, stub_map["CreateFileA"], stub_map["CreateFileA"])
    uc.hook_add(UC_HOOK_CODE, on_getfilesize, None, stub_map["GetFileSize"], stub_map["GetFileSize"])
    uc.hook_add(UC_HOOK_CODE, on_readfile, None, stub_map["ReadFile"], stub_map["ReadFile"])
    uc.hook_add(UC_HOOK_CODE, on_closehandle, None, stub_map["CloseHandle"], stub_map["CloseHandle"])
    uc.hook_add(UC_HOOK_CODE, on_writefile, None, stub_map["WriteFile"], stub_map["WriteFile"])
    uc.hook_add(UC_HOOK_CODE, on_exitprocess, None, stub_map["ExitProcess"], stub_map["ExitProcess"])
    uc.hook_add(UC_HOOK_CODE, on_cmdline, None, stub_map["GetCommandLineA"], stub_map["GetCommandLineA"])
    uc.hook_add(UC_HOOK_CODE, on_getstdhandle, None, stub_map["GetStdHandle"], stub_map["GetStdHandle"])
    uc.hook_add(UC_HOOK_CODE, on_loadlibrary, None, stub_map["LoadLibraryA"], stub_map["LoadLibraryA"])
    uc.hook_add(UC_HOOK_CODE, on_getprocaddress, None, stub_map["GetProcAddress"], stub_map["GetProcAddress"])

    try:
        uc.emu_start(CODE_BASE, 0xFFFFFFFFFFFFFFFF, count=instruction_limit)
    except Exception as error:  # noqa: BLE001
        raise RuntimeError(f"generated code fault: {error}")

    text = b"".join(state["stdout"]).decode("utf-8", "replace")
    if text.endswith(PAUSE_PROMPT):
        text = text[: -len(PAUSE_PROMPT)]
    return text, state["exit"]


# --------------------------------------------------------------------------- #
# driver
# --------------------------------------------------------------------------- #

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--nasm", default=os.environ.get("NASM", "nasm"))
    parser.add_argument("pattern", nargs="?", default="")
    args = parser.parse_args()

    os.makedirs(WORK_DIR, exist_ok=True)
    build = subprocess.run(
        [sys.executable, os.path.join(REPO_ROOT, "tools", "emu", "build_flat.py"),
         "--nasm", args.nasm,
         "--out", WORK_DIR],
        capture_output=True, text=True,
    )
    if build.returncode != 0:
        print(build.stdout, build.stderr)
        return 1
    with open(os.path.join(WORK_DIR, "entry.txt"), "r", encoding="utf-8") as handle:
        entry_addr = int(handle.read().strip() or "0")

    # Skip scratch files: editors and ad-hoc debugging drop tmp_*/scratch files
    # into the fixture directory, and picking them up turns the gate red randomly.
    fixtures = sorted(
        name for name in os.listdir(FIXTURE_DIR)
        if name.endswith(".void")
        and not name.startswith(("tmp_", "scratch_", "."))
    )
    if args.pattern:
        fixtures = [name for name in fixtures if args.pattern in name]

    # Only the pre-migration fixtures listed here use 0.3 semantics.
    # All newly added programs and direct calls compile in strict mode.
    with open(os.path.join(FIXTURE_DIR, "legacy-0.3.txt"), encoding="utf-8") as f:
        legacy = set(f.read().splitlines())
    passed = failed = skipped = 0
    for name in fixtures:
        stem = os.path.splitext(name)[0]
        with open(os.path.join(FIXTURE_DIR, name), "r", encoding="utf-8") as handle:
            raw_text = handle.read()
        req_match = re.search(r"^\s*//\s*@requires-env:\s*(\w+)", raw_text, re.MULTILINE)
        if req_match:
            env_var = req_match.group(1)
            if os.environ.get(env_var) != "1":
                print(f"skip {name}  (requires {env_var}=1)")
                skipped += 1
                continue
        source = raw_text.encode("utf-8")
        if name in legacy:
            source = b"// @void03\n" + source
        stdin_path = os.path.join(FIXTURE_DIR, stem + ".stdin")
        stdin_data = open(stdin_path, "rb").read() if os.path.exists(stdin_path) else b""
        error_path = os.path.join(FIXTURE_DIR, stem + ".expect_error")
        if os.path.exists(error_path):
            with open(error_path, "r", encoding="utf-8") as handle:
                wanted = handle.read().strip()
            try:
                manifest, compile_state = run_compiler(source, entry_addr, base_dir=FIXTURE_DIR)
            except RuntimeError as error:
                print(f"FAIL {name}: compiler fault instead of a diagnostic: {error}")
                failed += 1
                continue
            output = compile_state["stdout"].decode("utf-8", "replace")
            if manifest is not None:
                print(f"FAIL {name}: compiled successfully, expected error '{wanted}'")
                failed += 1
            elif wanted in output:
                print(f"ok   {name}  (rejected: {wanted})")
                passed += 1
            else:
                print(f"FAIL {name}: expected '{wanted}', got {output!r}")
                failed += 1
            continue

        expected_path = os.path.join(FIXTURE_DIR, stem + ".expected")
        expected = ""
        if os.path.exists(expected_path):
            with open(expected_path, "r", encoding="utf-8") as handle:
                expected = handle.read()

        try:
            manifest, compile_state = run_compiler(source, entry_addr, base_dir=FIXTURE_DIR)
        except RuntimeError as error:
            print(f"FAIL {name}: {error}")
            failed += 1
            continue
        if manifest is None:
            detail = compile_state["stdout"].decode("utf-8", "replace").strip().replace("\n", " | ")
            print(f"FAIL {name}: compile failed (exit={compile_state['exit']}) {detail}")
            failed += 1
            continue

        limit = 500_000_000 if req_match else 100_000_000
        try:
            actual, exit_code = run_generated(manifest, stdin_data=stdin_data, instruction_limit=limit)
        except RuntimeError as error:
            print(f"FAIL {name}: {error}")
            failed += 1
            continue

        if actual == expected:
            print(f"ok   {name}  ({exit_code if exit_code is not None else '?'})")
            passed += 1
        else:
            print(f"FAIL {name}")
            print(f"  expected: {expected!r}")
            print(f"  actual  : {actual!r}")
            failed += 1

    print(f"\n{passed} passed, {failed} failed, {skipped} skipped, {len(fixtures)} total")
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
