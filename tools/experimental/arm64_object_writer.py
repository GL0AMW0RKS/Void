"""Experimental reference serializer; not a production compiler dependency.

Serialize raw AArch64 machine code and symbol fixups into native objects.

Objects can be linked by the platform's linker; the Linux executable writer
also supports freestanding syscall-only code without a linker.
Offsets refer to the start of the instruction in little-endian .text.
Symbol names are exact linker names (Mach-O C symbols have a leading '_').
No implicit dynamic imports, code signatures or executable permissions.
"""
from __future__ import annotations

import argparse
import json
import os
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def pack(fmt, *values):
    return struct.pack("<" + fmt, *values)


def align(n, alignment):
    return (n + alignment - 1) & -alignment


def pad(out, alignment):
    out.extend(b"\0" * (align(len(out), alignment) - len(out)))


def cstring(value):
    if not isinstance(value, str) or not value or "\0" in value:
        raise ValueError("invalid symbol name")
    return value.encode("utf-8") + b"\0"


# kind -> ELF relocation, Mach-O relocation, opcode mask, opcode, immediate mask
KINDS = {
    "jump26": (282, 2, 0xfc000000, 0x14000000, 0x03ffffff),
    "call26": (283, 2, 0xfc000000, 0x94000000, 0x03ffffff),
    "page21": (275, 3, 0x9f000000, 0x90000000, 0x60ffffe0),
    "pageoff12": (277, 4, 0xffc00000, 0x91000000, 0x003ffc00),
}


def validated(code, symbol, relocations):
    if not code or len(code) % 4:
        raise ValueError("code must contain a whole number of 32-bit instructions")
    cstring(symbol)
    names = []
    records = []
    seen = set()
    for offset, target, kind in relocations:
        cstring(target)
        if type(offset) is not int or offset < 0 or offset % 4 or offset + 4 > len(code):
            raise ValueError("relocation offset outside aligned instruction")
        if offset in seen or kind not in KINDS:
            raise ValueError("duplicate relocation or unsupported relocation kind")
        _, _, mask, opcode, immediate = KINDS[kind]
        word = struct.unpack_from("<I", code, offset)[0]
        if word & mask != opcode or word & immediate:
            raise ValueError("relocation requires a matching zero-immediate instruction")
        seen.add(offset)
        if target != symbol and target not in names:
            names.append(target)
        records.append((offset, target, kind))
    return names, records


def string_table(names):
    out = bytearray(b"\0")
    indices = {}
    for name in names:
        indices[name] = len(out)
        out.extend(cstring(name))
    return bytes(out), indices


def write_elf_object(code, symbol="main", relocations=()):
    """Return ELF64 little-endian ET_REL, EM_AARCH64, with RELA entries."""
    names, records = validated(code, symbol, relocations)
    strings, offsets = string_table([symbol] + names)
    section_names = [".text", ".rela.text", ".symtab", ".strtab", ".shstrtab"]
    shstr, sn = string_table(section_names)
    syms = bytearray(24)
    syms.extend(pack("IBBHQQ", 0, 3, 0, 1, 0, 0))  # local STT_SECTION
    syms.extend(pack("IBBHQQ", offsets[symbol], 0x12, 0, 1, 0, len(code)))
    indices = {symbol: 2}
    for name in names:
        indices[name] = len(syms) // 24
        syms.extend(pack("IBBHQQ", offsets[name], 0x10, 0, 0, 0, 0))
    relas = b"".join(pack("QQq", offset, (indices[target] << 32) | KINDS[kind][0], 0)
                     for offset, target, kind in records)
    out = bytearray(64)
    sections = [bytes(64)]
    for name, body, typ, flags, link, info, alignment, entsize in [
        (".text", code, 1, 6, 0, 0, 4, 0),
        (".rela.text", relas, 4, 0x40, 3, 1, 8, 24),
        (".symtab", syms, 2, 0, 4, 2, 8, 24),
        (".strtab", strings, 3, 0, 0, 0, 1, 0),
        (".shstrtab", shstr, 3, 0, 0, 0, 1, 0),
    ]:
        pad(out, alignment)
        off = len(out)
        out.extend(body)
        sections.append(pack("IIQQQQIIQQ", sn[name], typ, flags, 0, off, len(body),
                             link, info, alignment, entsize))
    pad(out, 8)
    shoff = len(out)
    out.extend(b"".join(sections))
    out[:64] = pack("16sHHIQQQIHHHHHH", b"\x7fELF\x02\x01\x01", 1, 183, 1,
                    0, 0, shoff, 0, 64, 0, 0, 64, len(sections), 5)
    return bytes(out)


def write_macho_object(code, symbol="_main", relocations=()):
    """Return ARM64 MH_OBJECT with external BRANCH26/PAGE21/PAGEOFF12 relocations."""
    names, records = validated(code, symbol, relocations)
    strings, offsets = string_table([symbol] + names)
    indices = {name: i for i, name in enumerate([symbol] + names)}
    # Segment command, build version, symbol table and dynamic symbol table.
    command_size = 152 + 24 + 24 + 80
    textoff = align(32 + command_size, 4)
    relocoff = align(textoff + len(code), 4)
    # Mach-O relocations are conventionally ordered by descending address.
    raw_reloc = b"".join(
        pack("II", off, indices[target] | ((kind != "pageoff12") << 24)
             | (2 << 25) | (1 << 27) | (KINDS[kind][1] << 28))
        for off, target, kind in sorted(records, reverse=True)
    )
    symoff = align(relocoff + len(raw_reloc), 8)
    syms = pack("IBBHQ", offsets[symbol], 0x0f, 1, 0, 0)
    for name in names:
        syms += pack("IBBHQ", offsets[name], 1, 0, 0, 0)
    stroff = symoff + len(syms)
    header = pack("IIIIIIII", 0xfeedfacf, 0x0100000c, 0, 1, 4, command_size, 0, 0)
    segment = pack("II16sQQQQIIII", 0x19, 152, b"", 0, len(code), textoff,
                   len(code), 7, 7, 1, 0)
    section = pack("16s16sQQIIIIIIII", b"__text", b"__TEXT", 0, len(code), textoff,
                   2, relocoff if records else 0, len(records), 0x80000400, 0, 0, 0)
    build = pack("IIIIII", 0x32, 24, 1, 0x000b0000, 0x000b0000, 0)
    symtab = pack("IIIIII", 2, 24, symoff, len(indices), stroff, len(strings))
    dysymtab = pack("20I", 0xb, 80, 0, 0, 0, 1, 1, len(names), *([0] * 12))
    out = bytearray(header + segment + section + build + symtab + dysymtab)
    assert len(out) == textoff
    out.extend(code)
    pad(out, 4)
    out.extend(raw_reloc)
    pad(out, 8)
    out.extend(syms)
    out.extend(strings)
    return bytes(out)


def write_elf_executable(code):
    """Return a static freestanding Linux ARM64 ELF, entry at first instruction.

    Code must terminate using Linux AArch64 syscall ABI, and may not have
    unresolved imports. Uses one read/execute PT_LOAD and non-executable stack.
    """
    validated(code, "_start", ())
    base, code_offset = 0x400000, 0x1000
    size = code_offset + len(code)
    elf = pack("16sHHIQQQIHHHHHH", b"\x7fELF\x02\x01\x01", 2, 183, 1,
               base + code_offset, 64, 0, 0, 64, 56, 2, 0, 0, 0)
    load = pack("IIQQQQQQ", 1, 5, 0, base, base, size, size, 0x1000)
    stack = pack("IIQQQQQQ", 0x6474e551, 6, 0, 0, 0, 0, 0, 16)
    return (elf + load + stack).ljust(code_offset, b"\0") + code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("code", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--format", required=True, choices=["elf-object", "macho-object", "elf-executable", "macho-executable"])
    parser.add_argument("--symbol")
    parser.add_argument("--fixups", type=Path, help="JSON array of [offset, symbol, kind]")
    parser.add_argument("--link-input", action="append", type=Path, default=[],
                        help="additional object or source file for Mach-O executable linking")
    args = parser.parse_args()
    code = args.code.read_bytes()
    fixups = json.loads(args.fixups.read_text()) if args.fixups else []
    if args.link_input and args.format != "macho-executable":
        parser.error("--link-input only applies to macho-executable")
    if args.format == "macho-executable":
        if args.symbol not in (None, "_main"):
            parser.error("Mach-O executable requires _main")
        # Use the native platform linker for startup, system imports and
        # required ARM64 code signing rather than inventing a signature.
        if sys.platform != "darwin":
            parser.error("macho-executable requires the macOS SDK/linker")
        with tempfile.TemporaryDirectory(prefix="void-macho-") as directory:
            obj = Path(directory) / "main.o"
            exe = Path(directory) / "program"
            obj.write_bytes(write_macho_object(code, "_main", fixups))
            subprocess.run(["clang", "-arch", "arm64", str(obj),
                            *map(str, args.link_input), "-o", str(exe)], check=True)
            args.output.write_bytes(exe.read_bytes())
            os.chmod(args.output, 0o755)
        return
    if args.format == "elf-executable":
        if fixups or args.symbol not in (None, "_start"):
            parser.error("freestanding executable cannot contain unresolved relocations")
        result = write_elf_executable(code)
    else:
        writer = write_macho_object if args.format == "macho-object" else write_elf_object
        result = writer(code, args.symbol or ("_main" if args.format == "macho-object" else "main"), fixups)
    args.output.write_bytes(result)
    if args.format == "elf-executable":
        os.chmod(args.output, 0o755)


if __name__ == "__main__":
    main()
