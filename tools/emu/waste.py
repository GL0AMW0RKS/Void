"""Profile freestanding x86-64 C++ objects with an extern "C" long entry()."""
import argparse
from collections import Counter, OrderedDict
import json
from pathlib import Path
import struct
import subprocess
import tempfile

import capstone
import unicorn as uc
from unicorn import x86_const as x86
from bench import load_elf_object, STACK_BASE, STACK_SIZE


def register_family(name):
    for stem in ('a', 'b', 'c', 'd'):
        if name in (stem+'l', stem+'h', stem+'x', 'e'+stem+'x', 'r'+stem+'x'):
            return stem+'x'
    for stem in ('si', 'di', 'bp', 'sp'):
        if name in (stem, stem+'l', 'e'+stem, 'r'+stem):
            return stem
    if name.startswith('r') and name[1:2].isdigit():
        return name.rstrip('dwb')
    return name


def profile(obj, bound, budget):
    base, image, entry, bound_addr = load_elf_object(obj, 0x400000)
    cpu = uc.Uc(uc.UC_ARCH_X86, uc.UC_MODE_64)
    cpu.mem_map(base, (len(image) + 4095) & ~4095)
    cpu.mem_write(base, image)
    if bound_addr is not None:
        cpu.mem_write(bound_addr, struct.pack('<q', bound))
    cpu.mem_map(STACK_BASE, STACK_SIZE)
    cpu.reg_write(x86.UC_X86_REG_RSP, STACK_BASE + STACK_SIZE - 256)
    decoder = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
    decoder.detail = True
    decoded = {}
    repeated = Counter()
    seen = OrderedDict()
    lines = OrderedDict()
    stats = Counter(adjacent_load_candidates=0, line_fills=0, loads=0, integer_ops=0)
    last_load = None
    current = None

    def instruction(cpu, address, size, _):
        nonlocal current, last_load
        stats['instructions'] += 1
        if address not in decoded:
            ins = next(decoder.disasm(bytes(cpu.mem_read(address, size)), address))
            reads, writes = ins.regs_access()
            pure = ins.mnemonic in ('add', 'sub', 'imul', 'and', 'or', 'xor', 'shl', 'shr') and all(
                op.type != capstone.x86.X86_OP_MEM for op in ins.operands)
            load = ins.mnemonic in ('mov', 'movzx', 'movsx', 'movsxd') and any(
                op.type == capstone.x86.X86_OP_MEM for op in ins.operands)
            decoded[address] = (reads, writes, pure, load)
        reads, writes, pure, load = decoded[address]
        current = address
        if not load:
            last_load = None
        if pure:
            stats['integer_ops'] += 1
            key = (address, *(cpu.reg_read(getattr(x86, 'UC_X86_REG_' + decoder.reg_name(reg).upper()))
                              for reg in reads))
            if key in seen:
                repeated[address] += 1
                seen.move_to_end(key)
            else:
                seen[key] = True
                if len(seen) > 65536:
                    seen.popitem(last=False)

    def memory(cpu, access, address, size, value, _):
        nonlocal last_load
        if access == uc.UC_MEM_WRITE:
            last_load = None
            return
        stats['loads'] += 1
        reads, writes, _, load = decoded[current]
        if load:
            reads = {register_family(decoder.reg_name(reg)) for reg in reads}
            writes = {register_family(decoder.reg_name(reg)) for reg in writes}
            if last_load and last_load[0] != address // 64 and not last_load[1].intersection(reads):
                stats['adjacent_load_candidates'] += 1
            last_load = (address // 64, set(writes))
        # Fully associative 32 KiB read footprint. Ignore instruction fetches.
        while size:
            line, offset = divmod(address, 64)
            take = min(size, 64 - offset)
            if line not in lines:
                stats['line_fills'] += 1
                if len(lines) == 512:
                    stats['used_bytes'] += bin(lines.popitem(last=False)[1]).count('1')
            lines[line] = lines.get(line, 0) | (((1 << take) - 1) << offset)
            lines.move_to_end(line)
            address += take
            size -= take

    def finish(cpu, _):
        if cpu.reg_read(x86.UC_X86_REG_RAX) != 60:
            raise ValueError('expected a freestanding kernel without system calls')
        stats['result'] = cpu.reg_read(x86.UC_X86_REG_RDI)
        cpu.emu_stop()

    cpu.hook_add(uc.UC_HOOK_CODE, instruction)
    cpu.hook_add(uc.UC_HOOK_MEM_READ | uc.UC_HOOK_MEM_WRITE, memory)
    cpu.hook_add(uc.UC_HOOK_INSN, finish, None, 1, 0, x86.UC_X86_INS_SYSCALL)
    cpu.emu_start(entry, 0, count=budget)
    stats['used_bytes'] += sum(bin(mask).count('1') for mask in lines.values())
    return dict(stats, completed='result' in stats, repeated_integer_ops=sum(repeated.values()),
                unused_line_bytes=64 * stats['line_fills'] - stats['used_bytes'],
                hottest_repeats=[(hex(pc), n) for pc, n in repeated.most_common(5)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('source', type=Path)
    parser.add_argument('--bound', type=int, default=256)
    parser.add_argument('--budget', type=int, default=500000)
    args = parser.parse_args()
    if args.budget <= 0:
        parser.error('budget must be positive')
    with tempfile.TemporaryDirectory() as tmp:
        obj = Path(tmp, 'input.o')
        subprocess.run(['clang++', '--target=x86_64-linux-gnu', '-O3', '-ffreestanding',
                        '-fno-pic', '-fno-exceptions', '-fno-stack-protector', '-c',
                        args.source, '-o', obj], check=True)
        print(json.dumps(profile(obj, args.bound, args.budget), indent=2))
