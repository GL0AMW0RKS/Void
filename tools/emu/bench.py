#!/usr/bin/env python3
"""Measure Void against C at the instruction level on the same emulated CPU.

Both sides run inside Unicorn (QEMU's CPU core), so the comparison is "same machine,
same ISA, different compiler". Two numbers are reported:

  * retired instructions until exit (deterministic, ISA-level cost proxy)
  * host wall time (noisy; included for orientation only)

The Void side executes the machine code that `compiler/codegen.asm` emits. The C side
is compiled by clang with `-O2` for x86_64 Linux, freestanding (no libc), and linked
into a static ELF by the assembler stage of the C toolchain. A tiny ELF loader maps
its PT_LOAD segments into the emulator.

Usage:
    python3 tools/emu/bench.py [--nasm PATH] [--cc PATH] [--repeat N]

Both programs must be pure compute + one `exit(code)` so that no I/O runtime is
involved (Void's `print` still goes through msvcrt's printf, which would compare
different things).
"""

import argparse
import os
import struct
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import costmodel  # noqa: E402
import run_tests as rt  # noqa: E402

from unicorn import (  # noqa: E402
    Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_CODE, UC_HOOK_INSN,
)
from unicorn.x86_const import (  # noqa: E402
    UC_X86_INS_SYSCALL,
    UC_X86_REG_RAX, UC_X86_REG_RCX, UC_X86_REG_RDI, UC_X86_REG_RSI, UC_X86_REG_RDX,
    UC_X86_REG_RIP, UC_X86_REG_RSP,
)

STACK_BASE = 0x10000000
STACK_SIZE = 4 * 1024 * 1024
CODE_BASE = 0x140001000


# --------------------------------------------------------------------------- #
# workloads: (name, void source, equivalent C)
# --------------------------------------------------------------------------- #

VOID_NESTED = """
fn total(n) {
    if n < 1 {
        return 0
    }
    return n + total(n - 1)
}
print(total(N))
"""

C_NESTED = """
static long total(long n) {
    if (n < 1) return 0;
    return n + total(n - 1);
}
"""

VOID_FIB = """
fn fib(n) {
    if n < 2 {
        return n
    }
    return fib(n - 1) + fib(n - 2)
}
print(fib(N))
"""

C_FIB = """
static long fib(long n) {
    if (n < 2) return n;
    return fib(n - 1) + fib(n - 2);
}
"""

VOID_DIVMOD = """
fn work(n) {
    acc = 0
    for i in 1..n {
        acc = acc + i / 3 + i % 7
    }
    return acc
}
print(work(N))
"""

C_DIVMOD = """
static long work(long n) {
    long acc = 0;
    for (long i = 1; i < n; i++) acc += i / 3 + i % 7;
    return acc;
}
"""

VOID_XORSHIFT = """
fn work(n) {
    x = 2463534242
    acc = 0
    for i in 0..n {
        x = x ^ (x << 13)
        x = x ^ ((x >> 7) & 72057594037927935)
        x = x ^ (x << 17)
        if (x & 1) != 0 {
            acc = acc + (x & 255)
        } else {
            acc = acc ^ (x & 1023)
        }
    }
    return acc
}
print(work(N))
"""

C_XORSHIFT = """
static long work(long n) {
    long x = 2463534242L;
    long acc = 0;
    for (long i = 0; i < n; i++) {
        x = x ^ (x << 13);
        x = x ^ ((x >> 7) & 72057594037927935L);
        x = x ^ (x << 17);
        if ((x & 1) != 0) {
            acc = acc + (x & 255);
        } else {
            acc = acc ^ (x & 1023);
        }
    }
    return acc;
}
"""

VOID_COLLATZ = """
fn work(n) {
    total = 0
    for start in 1..n {
        v = start
        steps = 0
        while v > 1 {
            if (v & 1) == 0 {
                v = v >> 1
            } else {
                v = v * 3 + 1
            }
            steps = steps + 1
        }
        total = total + steps
    }
    return total
}
print(work(N))
"""

C_COLLATZ = """
static long work(long n) {
    long total = 0;
    for (long start = 1; start < n; start++) {
        long v = start;
        long steps = 0;
        while (v > 1) {
            if ((v & 1) == 0) {
                v = v >> 1;
            } else {
                v = v * 3 + 1;
            }
            steps++;
        }
        total += steps;
    }
    return total;
}
"""

VOID_SIEVE = """
fn work(n) {
    flags = vec(n)
    for i in 0..n { push(flags, 1) }
    flags[0] = 0
    flags[1] = 0
    p = 2
    while p * p < n {
        if flags[p] != 0 {
            m = p * p
            while m < n {
                flags[m] = 0
                m = m + p
            }
        }
        p = p + 1
    }
    total = 0
    for i in 2..n {
        if flags[i] != 0 { total = total + i }
    }
    return total
}
print(work(N))
"""

C_SIEVE = """
static long g_flags[2048];
static long work(long n) {
    for (long i = 0; i < n; i++) g_flags[i] = 1;
    g_flags[0] = 0;
    g_flags[1] = 0;
    for (long p = 2; p * p < n; p++) {
        if (g_flags[p]) {
            for (long m = p * p; m < n; m += p) g_flags[m] = 0;
        }
    }
    long total = 0;
    for (long i = 2; i < n; i++) {
        if (g_flags[i]) total += i;
    }
    return total;
}
"""

WORKLOADS = [
    ("fib(22)", VOID_FIB, C_FIB, 22, "transform"),
    ("rec div+mod 20000", VOID_DIVMOD, C_DIVMOD, 20000, "transform"),
    ("xorshift mix 5000", VOID_XORSHIFT, C_XORSHIFT, 5000, "codegen"),
    ("collatz steps 500", VOID_COLLATZ, C_COLLATZ, 500, "codegen"),
    ("sieve primes 1000", VOID_SIEVE, C_SIEVE, 1000, "codegen"),
]


# --------------------------------------------------------------------------- #
# helpers
# --------------------------------------------------------------------------- #

def count_void(source):
    """Compile Void source, run the emitted machine code, count instructions."""
    manifest, state = rt.run_compiler(source.encode(), 0, legacy=True)
    if manifest is None:
        raise RuntimeError(f"Void compile failed: {state['stdout']!r}")
    code_len, import_offset, code_end = struct.unpack("<QQQ", manifest[:24])
    code = manifest[152:152 + code_len]

    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    virtual_size = len(code)
    if rt.LAST_PE:
        pe = rt.LAST_PE[8:]
        peoff, = struct.unpack_from("<I", pe, 60)
        opt_size, = struct.unpack_from("<H", pe, peoff + 20)
        virtual_size, = struct.unpack_from("<I", pe, peoff + 24 + opt_size + 8)
    uc.mem_map(CODE_BASE, rt.round_up(max(len(code), virtual_size)) + 0x1000)
    uc.mem_write(CODE_BASE, code)

    # stubs for the three kernel imports: handle 1, WriteFile discarded, exit stops.
    stubs = bytearray(0x100)
    stubs[0x00:0x06] = b"\xB8\x01\x00\x00\x00\xC3"
    stubs[0x10] = 0xC3
    stubs[0x20] = 0xF4
    stubs[0x30:0x3B] = b"\xB8\xFF\xFF\xFF\xFF\xC3\x90\x90\x90\x90\x90"
    stubs[0x40:0x49] = b"\x31\xC0\xC3\x90\x90\x90\x90\x90\x90"
    stubs[0x50:0x59] = b"\x31\xC0\xC3\x90\x90\x90\x90\x90\x90"
    stubs[0x60:0x69] = b"\xB8\x01\x00\x00\x00\xC3\x90\x90\x90\x90"
    stubs[0x70] = 0xC3
    uc.mem_map(rt.STUB_BASE, 0x1000)
    uc.mem_write(rt.STUB_BASE, bytes(stubs))
    iat_base = CODE_BASE + import_offset + rt.IAT_ENTRY_OFFSET
    for index, name in enumerate(rt.IMPORT_NAMES):
        address = {
            "GetStdHandle": rt.STUB_BASE + 0x00,
            "WriteFile": rt.STUB_BASE + 0x10,
            "ExitProcess": rt.STUB_BASE + 0x20,
            "CreateFileA": rt.STUB_BASE + 0x30,
            "ReadFile": rt.STUB_BASE + 0x40,
            "GetFileSize": rt.STUB_BASE + 0x50,
            "CloseHandle": rt.STUB_BASE + 0x60,
            "GetCommandLineA": rt.STUB_BASE + 0x70,
            "LoadLibraryA": rt.STUB_BASE + 0x80,
            "GetProcAddress": rt.STUB_BASE + 0x90,
        }[name]
        uc.mem_write(iat_base + index * 8, struct.pack("<Q", address))

    uc.mem_map(STACK_BASE, STACK_SIZE)
    uc.reg_write(UC_X86_REG_RSP, STACK_BASE + STACK_SIZE - 0x100)

    counter = {"n": 0, "exit": None}
    decoder = costmodel.Decoder(lambda address, size: bytes(uc.mem_read(address, size)))
    model = costmodel.CostModel()

    def on_code(uc_ref, address, size, user_data):
        counter["n"] += 1
        model.step(decoder.get(address, size))

    def on_exit(uc_ref, address, size, user_data):
        counter["exit"] = uc_ref.reg_read(UC_X86_REG_RCX) & 0xFFFFFFFF
        uc_ref.emu_stop()
        return True

    def on_syscall(uc_ref, user_data):
        # defensive: halt on any unexpected syscall
        uc_ref.emu_stop()

    uc.hook_add(UC_HOOK_CODE, on_code, None, CODE_BASE, CODE_BASE + code_end)
    uc.hook_add(UC_HOOK_CODE, on_exit, None, rt.STUB_BASE + 0x20, rt.STUB_BASE + 0x20)
    uc.hook_add(UC_HOOK_INSN, on_syscall, None, 1, 0, UC_X86_INS_SYSCALL)
    started = time.time()
    uc.emu_start(CODE_BASE, 0xFFFFFFFFFFFFFFFF, count=2_000_000_000)
    stats = model.result()
    stats["elapsed"] = time.time() - started
    stats["unknown"] = len(decoder.unknown_mnemonics)
    stats["missing_mnemonics"] = set(decoder.unknown_mnemonics)
    return stats


C_SOURCE_TEMPLATE = """
/* The bound is read from a volatile global so the optimiser cannot closed-form the
   loop; the harness writes it before starting the code. */
volatile long g_bound = 0;

{body}

long entry(void) {{
    return {call};
}}
"""


def compile_c_object(cc, c_body, call_expr, out_dir):
    src = C_SOURCE_TEMPLATE.format(body=c_body, call=call_expr)
    c_path = os.path.join(out_dir, "bench.c")
    obj_path = os.path.join(out_dir, "bench.o")
    with open(c_path, "w", encoding="utf-8") as handle:
        handle.write(src)
    subprocess.run(
        [cc, "--target=x86_64-unknown-linux-gnu", "-O2", "-fno-pic",
         "-fno-stack-protector", "-fno-asynchronous-unwind-tables",
         "-c", c_path, "-o", obj_path],
        check=True, capture_output=True, text=True,
    )
    return obj_path


# --------------------------------------------------------------------------- #
# Minimal ELF64-x86_64 relocatable-object loader
#
# The host has no Linux toolchain, so instead of linking we lay the object's
# sections out ourselves and apply its relocations. That is enough for a single
# freestanding compute translation unit.
# --------------------------------------------------------------------------- #

SHT_PROGBITS = 1
SHT_NOBITS = 8
SHT_SYMTAB = 2
SHT_RELA = 4
R_X86_64_64 = 1
R_X86_64_PC32 = 2
R_X86_64_PLT32 = 4
R_X86_64_32 = 10
R_X86_64_32S = 11


def load_elf_object(path, base):
    data = open(path, "rb").read()
    if data[:4] != b"\x7fELF":
        raise RuntimeError("not an ELF object")
    shoff = struct.unpack_from("<Q", data, 0x28)[0]
    shentsize = struct.unpack_from("<H", data, 0x3A)[0]
    shnum = struct.unpack_from("<H", data, 0x3C)[0]
    shstrndx = struct.unpack_from("<H", data, 0x3E)[0]

    sections = []
    for index in range(shnum):
        off = shoff + index * shentsize
        name, stype, flags, addr, offset, size, link, info, align, entsize = \
            struct.unpack_from("<IIQQQQIIQQ", data, off)
        sections.append({"name_off": name, "type": stype, "flags": flags,
                         "addr": addr, "offset": offset, "size": size,
                         "link": link, "info": info, "entsize": entsize})

    def cstr(offset):
        end = data.index(b"\0", offset)
        return data[offset:end].decode()

    strtab = sections[shstrndx]
    for index, section in enumerate(sections):
        section["name"] = cstr(strtab["offset"] + section["name_off"])

    # Lay out allocated sections (PROGBITS) consecutively, 16-byte aligned.
    placement = {}
    cursor = base
    for index, section in enumerate(sections):
        if section["type"] not in (SHT_PROGBITS, SHT_NOBITS) or section["size"] == 0:
            continue
        cursor = (cursor + 15) // 16 * 16
        section["vaddr"] = cursor
        placement[index] = cursor
        cursor += section["size"]

    # Symbol table.
    symbols = []
    for section in sections:
        if section["type"] != SHT_SYMTAB:
            continue
        strtab_offset = sections[section["link"]]["offset"]
        count = section["size"] // section["entsize"]
        for i in range(count):
            off = section["offset"] + i * section["entsize"]
            name_off, info, other, shndx, value, size = struct.unpack_from("<IBBHQQ", data, off)
            end = data.index(b"\0", strtab_offset + name_off)
            name = data[strtab_offset + name_off:end].decode()
            symbols.append({"name": name, "shndx": shndx, "value": value})

    def symbol_address(index):
        symbol = symbols[index]
        if symbol["shndx"] in placement:
            return placement[symbol["shndx"]] + symbol["value"]
        if symbol["shndx"] == 0xFFF1:      # SHN_ABS
            return symbol["value"]
        raise RuntimeError(f"unsupported symbol binding: {symbol['name']}")

    # Apply relocations.
    patches = {}
    for section in sections:
        if section["type"] != SHT_RELA:
            continue
        target = section["info"]
        if target not in placement:
            continue
        count = section["size"] // section["entsize"]
        for i in range(count):
            off = section["offset"] + i * section["entsize"]
            r_offset, r_info, r_addend = struct.unpack_from("<QQq", data, off)
            sym_index = r_info >> 32
            r_type = r_info & 0xFFFFFFFF
            place = placement[target] + r_offset
            value = symbol_address(sym_index) + r_addend
            if r_type in (R_X86_64_PC32, R_X86_64_PLT32):
                value -= place
                width = 4
            elif r_type in (R_X86_64_64,):
                width = 8
            elif r_type in (R_X86_64_32, R_X86_64_32S):
                width = 4
            else:
                raise RuntimeError(f"unsupported relocation type {r_type}")
            patches[place] = (value, width)

    # Build the image.
    lo = min(placement.values())
    hi = max(list(placement.values()) + [s["vaddr"] + s["size"] for s in sections
                                         if "vaddr" in s])
    image = bytearray(hi - lo + 0x1000)
    for index, vaddr in placement.items():
        section = sections[index]
        if section["type"] != SHT_PROGBITS:
            continue                      # .bss stays zero-filled
        blob = data[section["offset"]:section["offset"] + section["size"]]
        image[vaddr - lo:vaddr - lo + len(blob)] = blob
    for place, (value, width) in patches.items():
        fmt = "<i" if width == 4 else "<q"
        if width == 4:
            value &= 0xFFFFFFFF
        struct.pack_into(fmt, image, place - lo, value if width == 8 else
                         struct.unpack("<i", struct.pack("<I", value))[0])

    # Entry: call `entry`, then exit(rax) through a syscall the harness intercepts.
    entry_symbol = next((s for s in symbols if s["name"] == "entry"), None)
    if entry_symbol is None:
        raise RuntimeError("no `entry` symbol in the C object")
    entry = symbol_address(symbols.index(entry_symbol))
    stub = lo + len(image) - 0x40
    stub_code = b"\xE8" + struct.pack("<i", entry - (stub + 5)) + \
                b"\x89\xC7" + b"\xB8" + struct.pack("<I", 60) + b"\x0F\x05"
    image[stub - lo:stub - lo + len(stub_code)] = stub_code

    bound_symbol = next((s for s in symbols if s["name"] == "g_bound"), None)
    bound_address = symbol_address(symbols.index(bound_symbol)) if bound_symbol else None
    return lo, bytes(image), stub, bound_address


def count_c(object_path, bound):
    lo, image, stub, bound_address = load_elf_object(object_path, 0x400000)
    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    uc.mem_map(lo, rt.round_up(len(image)))
    uc.mem_write(lo, image)
    if bound_address is not None:
        uc.mem_write(bound_address, struct.pack("<q", bound))
    uc.mem_map(STACK_BASE, STACK_SIZE)
    uc.reg_write(UC_X86_REG_RSP, STACK_BASE + STACK_SIZE - 0x100)

    counter = {"n": 0, "exit": None}
    decoder = costmodel.Decoder(lambda address, size: bytes(uc.mem_read(address, size)))
    model = costmodel.CostModel()

    def on_code(uc_ref, address, size, user_data):
        counter["n"] += 1
        model.step(decoder.get(address, size))

    def on_syscall(uc_ref, user_data):
        counter["exit"] = uc_ref.reg_read(UC_X86_REG_RDI) & 0xFFFFFFFF
        uc_ref.emu_stop()

    uc.hook_add(UC_HOOK_CODE, on_code, None, lo, lo + len(image))
    uc.hook_add(UC_HOOK_INSN, on_syscall, None, 1, 0, UC_X86_INS_SYSCALL)
    started = time.time()
    uc.emu_start(stub, 0xFFFFFFFFFFFFFFFF, count=2_000_000_000)
    stats = model.result()
    stats["elapsed"] = time.time() - started
    stats["unknown"] = len(decoder.unknown_mnemonics)
    stats["missing_mnemonics"] = set(decoder.unknown_mnemonics)
    return stats


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--nasm", default=os.environ.get("NASM", "nasm"))
    parser.add_argument("--cc", default=os.environ.get("CC", "clang"))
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

    print(f"{'workload':20s} {'Void instr':>10s} {'C instr':>10s} {'instr':>8s}  "
          f"{'Void cyc':>10s} {'C cyc':>10s} {'cycle':>8s}  kind")
    rows = []
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for name, void_tpl, c_body, n, kind in WORKLOADS:
            void_src = void_tpl.replace("N", str(n))
            c_body_formatted = c_body
            # The bound comes from the volatile global so the optimiser cannot
            # replace the loop with a closed form.
            if "sum" in name:
                call_expr = "total(g_bound)"
            elif "fib" in name:
                call_expr = "fib(g_bound)"
            else:
                call_expr = "work(g_bound)"

            try:
                void = count_void(void_src)
            except RuntimeError as error:
                print(f"{name:20s}  Void failed: {error}")
                failures += 1
                continue
            try:
                obj = compile_c_object(args.cc, c_body_formatted, call_expr, tmp)
                c = count_c(obj, n)
            except (subprocess.CalledProcessError, RuntimeError) as error:
                print(f"{name:20s}  C failed: {error}")
                failures += 1
                continue

            instr_ratio = void["instructions"] / c["instructions"] if c["instructions"] else float("inf")
            cycle_ratio = void["cycles"] / c["cycles"] if c["cycles"] else float("inf")
            rows.append((name, void, c, instr_ratio, cycle_ratio, kind))
            print(f"{name:20s} {void['instructions']:10d} {c['instructions']:10d} {instr_ratio:8.5f}  "
                  f"{void['cycles']:10.0f} {c['cycles']:10.0f} {cycle_ratio:8.5f}  {kind}")

    if rows:
        print()
        print("cycle model:", costmodel.describe())
        codegen_rows = [r for r in rows if r[5] == "codegen"]
        if codegen_rows:
            worst_cg = max(codegen_rows, key=lambda row: row[4])
            print(f"worst anti-opt codegen cycle ratio: {worst_cg[0]} {worst_cg[4]:.2f}x")
        worst = max(rows, key=lambda row: row[4])
        print(f"worst overall cycle ratio: {worst[0]} {worst[4]:.2f}x")
        missing = set()
        for row in rows:
            missing |= row[1].get("missing_mnemonics", set())
            missing |= row[2].get("missing_mnemonics", set())
        if missing:
            print("cost table defaults used for:", ", ".join(sorted(missing)))

    print("\nratio < 1.00 means Void executed fewer instructions than clang -O2 C.")
    print("Only workloads clang cannot rewrite into a closed form are included:")
    print("Both ran on the same emulated CPU; only the compiler differs.")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
