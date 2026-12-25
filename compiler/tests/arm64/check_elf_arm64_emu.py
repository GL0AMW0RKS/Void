#!/usr/bin/env python3
"""Load a directly packaged ARM64 ELF and emulate its Linux exit syscall."""
import struct
import subprocess
import tempfile
from pathlib import Path
try:
    from unicorn import Uc, UC_ARCH_ARM64, UC_MODE_ARM, UC_HOOK_INTR
    from unicorn.arm64_const import UC_ARM64_REG_X0, UC_ARM64_REG_X8
except ImportError:
    print("SKIP: Unicorn ARM64 emulator is not installed")
    raise SystemExit(0)

ROOT = Path(__file__).resolve().parents[3]
with tempfile.TemporaryDirectory() as dirname:
    p = Path(dirname)
    raw = p / "exit.bin"
    exe = p / "exit"
    # mov x0,42; mov x8,93 (Linux exit); svc #0
    raw.write_bytes(struct.pack("<III", 0xd2800540, 0xd2800ba8, 0xd4000001))
    subprocess.run(["bash", "scripts/package_arm64_code.sh", str(raw), str(exe),
                    "elf-executable"], cwd=ROOT, check=True)
    data = exe.read_bytes()
    assert data[:7] == b"\x7fELF\x02\x01\x01"
    e_type, machine, version, entry, phoff = struct.unpack_from("<HHIQQ", data, 16)
    assert (e_type, machine, version) == (2, 183, 1)
    entsize, count = struct.unpack_from("<HH", data, 54)
    assert entsize == 56 and count >= 1
    uc = Uc(UC_ARCH_ARM64, UC_MODE_ARM)
    mapped = False
    for i in range(count):
        p_type, flags, offset, va, _, filesz, memsz, alignment = struct.unpack_from(
            "<IIQQQQQQ", data, phoff+i*entsize)
        if p_type != 1:
            continue
        assert filesz <= memsz and offset+filesz <= len(data)
        lo = va & ~4095
        length = ((va + memsz + 4095) & ~4095)-lo
        uc.mem_map(lo, length)
        uc.mem_write(va, data[offset:offset+filesz])
        mapped |= bool(flags & 1 and va <= entry < va+filesz)
    assert mapped
    exits = []
    def syscall(emu, interrupt, user_data):
        assert emu.reg_read(UC_ARM64_REG_X8) == 93, "unexpected Linux syscall"
        exits.append(emu.reg_read(UC_ARM64_REG_X0))
        emu.emu_stop()
    uc.hook_add(UC_HOOK_INTR, syscall)
    uc.emu_start(entry, entry+len(raw.read_bytes()), count=50)
    assert exits == [42]
    print("PASS: packaged ARM64 ELF mapped and executed Linux exit(42) under Unicorn")
