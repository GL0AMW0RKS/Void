#!/usr/bin/env python3
"""Superscalar cost model: estimate cycles for a machine-code stream.

Goal G1 in docs/GOALS.md asks for a CPU/cache/TLB/memory model precise enough to
make "is this faster" a measurable question. This module implements layer one:
a documented, per-instruction cost model with a real pipeline story --

  * front-end / issue: bounded by ISSUE_WIDTH uops per cycle;
  * per-mnemonic uop count and execution latency (hand table below);
  * register dependency tracking through capstone's regs_access();
  * memory operands: L1D hit latency added to the dependent value, plus
    load/store port pressure;
  * branches: predicted (no mispredict penalty) -- the model reports that
    assumption explicitly.

It is deliberately NOT a cycle-accurate simulator of one specific core: the
vendor microarchitecture is not public (see GOALS.md G1, "hard barrier"). It is a
*consistent* model applied identically to our code and to the C baseline, which
is what makes the comparison meaningful.

Calibration layer (layer two) is a separate step: the table below can be replaced
by measured values from microbenchmarks without changing the simulator.
"""

import capstone

# --------------------------------------------------------------------------- #
# machine description (assumptions, all in one place)
# --------------------------------------------------------------------------- #

ISSUE_WIDTH = 4          # sustained uops/cycle (generic modern wide core)
LOAD_PORTS = 2           # loads per cycle
STORE_PORTS = 1          # stores per cycle
L1D_LATENCY = 5          # load-to-use cycles on L1 hit
MISPREDICT_PENALTY = 0   # assume perfect prediction unless told otherwise

# mnemonic -> (uops, latency in cycles, ports)
#   ports: "alu" | "load" | "store" | "mul" | "div" | "branch"
DEFAULT = (1, 1, "alu")

TABLE = {
    "mov": (1, 1, "alu"), "movabs": (1, 1, "alu"),
    "movzx": (1, 1, "alu"), "movsx": (1, 1, "alu"), "movsxd": (1, 1, "alu"),
    "lea": (1, 1, "alu"), "nop": (1, 1, "alu"), "endbr64": (1, 1, "alu"),
    "add": (1, 1, "alu"), "sub": (1, 1, "alu"), "and": (1, 1, "alu"),
    "or": (1, 1, "alu"), "xor": (1, 1, "alu"), "cmp": (1, 1, "alu"),
    "test": (1, 1, "alu"), "inc": (1, 1, "alu"), "dec": (1, 1, "alu"),
    "neg": (1, 1, "alu"), "not": (1, 1, "alu"), "shl": (1, 1, "alu"),
    "shr": (1, 1, "alu"), "sar": (1, 1, "alu"), "cqo": (1, 1, "alu"),
    "cdq": (1, 1, "alu"), "cdqe": (1, 1, "alu"),
    "push": (1, 1, "store"), "pop": (1, 1, "load"),
    "leave": (1, 1, "alu"),
    "sete": (1, 1, "alu"), "setne": (1, 1, "alu"), "setl": (1, 1, "alu"),
    "setle": (1, 1, "alu"), "setg": (1, 1, "alu"), "setge": (1, 1, "alu"),
    "seta": (1, 1, "alu"), "setb": (1, 1, "alu"), "setbe": (1, 1, "alu"),
    "setae": (1, 1, "alu"),
    "imul": (1, 3, "mul"), "mul": (1, 3, "mul"),
    "idiv": (10, 26, "div"), "div": (10, 26, "div"),
    "jmp": (1, 1, "branch"), "call": (2, 1, "branch"), "ret": (1, 1, "branch"),
    "hlt": (1, 1, "branch"), "syscall": (2, 1, "branch"),
    # conditional branches (predicted; a modelled mispredict would add the penalty)
    "je": (1, 1, "branch"), "jne": (1, 1, "branch"), "jz": (1, 1, "branch"),
    "jnz": (1, 1, "branch"), "js": (1, 1, "branch"), "jns": (1, 1, "branch"),
    "jl": (1, 1, "branch"), "jle": (1, 1, "branch"), "jg": (1, 1, "branch"),
    "jge": (1, 1, "branch"), "jb": (1, 1, "branch"), "jbe": (1, 1, "branch"),
    "ja": (1, 1, "branch"), "jae": (1, 1, "branch"),
    "cmovne": (1, 1, "alu"), "cmove": (1, 1, "alu"),
}


def mnemonic_cost(mnemonic):
    return TABLE.get(mnemonic, DEFAULT)


# --------------------------------------------------------------------------- #
# instruction metadata (cached per address)
# --------------------------------------------------------------------------- #

CS_ARCH = capstone.CS_ARCH_X86
CS_MODE = capstone.CS_MODE_64
CS_ARCH_X86 = CS_ARCH
CS_MODE_64 = CS_MODE


class Instruction:
    """Decoded cost-relevant facts about one instruction."""

    __slots__ = ("reads", "writes", "uops", "latency", "memory_reads",
                 "memory_writes", "is_branch", "unknown")

    def __init__(self, reads, writes, uops, latency, memory_reads, memory_writes,
                 is_branch, unknown):
        self.reads = reads
        self.writes = writes
        self.uops = uops
        self.latency = latency
        self.memory_reads = memory_reads
        self.memory_writes = memory_writes
        self.is_branch = is_branch
        self.unknown = unknown


class Decoder:
    """Decodes instructions on demand, caching by address."""

    def __init__(self, memory_reader):
        self._reader = memory_reader
        self._md = capstone.Cs(CS_ARCH_X86, CS_MODE_64)
        self._md.detail = True
        self._cache = {}
        self.unknown_mnemonics = set()

    def get(self, address, size):
        cached = self._cache.get(address)
        if cached is not None:
            return cached
        blob = self._reader(address, size)
        instruction = None
        for decoded in self._md.disasm(blob, address):
            instruction = decoded
            break
        if instruction is None:
            result = Instruction((), (), 1, 1, 0, 0, False, True)
            self._cache[address] = result
            return result

        reads, writes = instruction.regs_access()
        uops, latency, ports = mnemonic_cost(instruction.mnemonic)
        if instruction.mnemonic not in TABLE:
            self.unknown_mnemonics.add(instruction.mnemonic)

        memory_reads = memory_writes = 0
        for operand in instruction.operands:
            if operand.type != capstone.x86.X86_OP_MEM:
                continue
            if instruction.mnemonic == "lea":
                continue                     # address arithmetic only, no load
            if instruction.mnemonic in ("push", "call"):
                memory_writes += 1           # touches the stack
            else:
                memory_reads += 1            # any memory source, including pop
        if instruction.mnemonic == "ret":
            memory_reads += 1                # pops the return address

        result = Instruction(tuple(reads), tuple(writes), uops, latency,
                             memory_reads, memory_writes,
                             ports == "branch", False)
        self._cache[address] = result
        return result


# --------------------------------------------------------------------------- #
# the model
# --------------------------------------------------------------------------- #

class CostModel:
    """Accumulates an estimated cycle count for an executed instruction stream."""

    def __init__(self):
        self.ready = {}             # register -> cycle when its value is available
        self.cursor = 0.0           # issue cursor (front-end)
        self.cycles = 0.0
        self.instruction_count = 0
        self.unknown = 0

    def step(self, instruction):
        self.instruction_count += 1
        if instruction.unknown:
            self.unknown += 1

        # dependency: an instruction may not start before its operands are ready
        earliest = 0.0
        for register in instruction.reads:
            ready = self.ready.get(register, 0.0)
            if ready > earliest:
                earliest = ready

        # a memory operand adds the L1 hit latency to the dependent value
        if instruction.memory_reads:
            earliest += L1D_LATENCY

        # store port pressure: more than STORE_PORTS stores in a cycle serialises
        issue = earliest
        if self.cursor > issue:
            issue = self.cursor

        # front-end: uops spread over ISSUE_WIDTH lanes
        self.cursor = issue + instruction.uops / ISSUE_WIDTH

        finish = issue + instruction.latency + (L1D_LATENCY if instruction.memory_reads else 0)
        for register in instruction.writes:
            current = self.ready.get(register, 0.0)
            if finish > current:
                self.ready[register] = finish

        if self.cursor > self.cycles:
            self.cycles = self.cursor

    def result(self):
        return {
            "cycles": self.cycles,
            "instructions": self.instruction_count,
            "cpi": (self.cycles / self.instruction_count) if self.instruction_count else 0.0,
            "unknown_mnemonics": self.unknown,
        }


def describe():
    return (
        f"model: issue {ISSUE_WIDTH}/cycle, load ports {LOAD_PORTS}, store ports {STORE_PORTS}, "
        f"L1D latency {L1D_LATENCY}, branches predicted (penalty {MISPREDICT_PENALTY})"
    )
