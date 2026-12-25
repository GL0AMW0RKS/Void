#!/usr/bin/env python3
"""EXPERIMENTAL scalar ARM64 state-source adapter. Python is build-time only.
Emits native assembly (including the assembly runtime), no generated C.
Only the freestanding state language subset is accepted; unsupported syntax
fails explicitly. Existing x86 frontend remains the semantic reference.
"""
import argparse
import re
import sys
from pathlib import Path

class Error(Exception):
    pass

TOKEN = re.compile(r"//[^\n]*|\s+|[A-Za-z_][A-Za-z_0-9]*|[0-9]+|\.\.|\+=|[()+*%,=\[\]{}.-]")
RESERVED = set("state query min max by tie plan flat blocks seed rand input put delete each dump batch print let for in".split())

class Compiler:
    def __init__(self, source):
        self.tokens = []
        pos = 0
        while pos < len(source):
            match = TOKEN.match(source, pos)
            if not match:
                raise Error(f"invalid token at line {source.count(chr(10), 0, pos)+1}")
            word = match[0]
            if not word.isspace() and not word.startswith("//"):
                self.tokens.append(word)
            pos = match.end()
        self.tokens.append("<eof>")
        self.i = self.ids = self.slots = 0
        self.code = []
        self.variables = {}
        self.fields = {}
        self.queries = {}
        self.desc = []
        self.block_plans = 0
        self.depth = 0

    def emit(self, *lines):
        self.code.extend(lines)

    def peek(self):
        return self.tokens[self.i]

    def pop(self):
        word = self.peek()
        if word == "<eof>":
            raise Error("unexpected end of source")
        self.i += 1
        return word

    def expect(self, word):
        got = self.pop()
        if got != word:
            raise Error(f"expected {word!r}, found {got!r}")

    def name(self):
        n = self.pop()
        if not re.fullmatch(r"[A-Za-z_][A-Za-z_0-9]*", n) or n in RESERVED:
            raise Error(f"invalid identifier {n!r}")
        return n

    def number(self):
        n = self.pop()
        if not n.isdecimal() or int(n) > 0xffffffff:
            raise Error(f"invalid u32 literal {n!r}")
        return int(n)

    def imm(self, reg, n):
        self.emit(f"movz {reg}, #{n&65535}", f"movk {reg}, #{(n>>16)&65535}, lsl #16")

    def label(self):
        self.ids += 1
        return f"Lvs_{self.ids}"

    def addr(self, reg, sym):
        self.emit(f"ADDR {reg},{sym}")

    def slot(self):
        if self.slots >= 128:
            raise Error("too many variable/loop slots")
        n = self.slots
        self.slots += 1
        return n

    def store(self, slot):
        self.emit(f"str w0,[x29,#{32+slot*4}]")

    def load(self, slot, reg="w0"):
        self.emit(f"ldr {reg},[x29,#{32+slot*4}]")

    def push(self):
        self.emit("str x0,[sp,#-16]!")

    def pop_to(self, reg):
        self.emit(f"ldr {reg},[sp],#16")

    def call(self, fn):
        self.emit(f"bl FN({fn})")

    def checked(self, fn):
        self.call(fn)
        self.emit("cbnz w0,Lvs_fail")

    def field(self):
        n = self.name()
        if n not in self.fields:
            raise Error(f"unknown field {n}")
        return self.fields[n]

    def expr(self, min_prec=0):
        t = self.peek()
        if t.isdecimal():
            self.imm("w0", self.number())
        elif t == "(":
            self.pop()
            self.expr()
            self.expect(")")
        elif t == "rand":
            self.pop()
            self.expect("(")
            self.expect(")")
            self.addr("x0","Lvs_mt")
            self.call("void_a64_state_rand")
        elif t == "input":
            raise Error("input() requires state object streaming ABI; not supported by this adapter")
        else:
            n = self.name()
            if n in self.queries and self.peek() == "(":
                self.pop()
                self.expr()
                self.expect(")")
                self.emit("mov w2,w0", "mov x0,x19")
                self.imm("w1", self.queries[n])
                self.call("void_a64_state_query")
                self.emit("cmn x0,#1", "b.eq Lvs_fail")
            elif n in self.variables:
                self.load(self.variables[n])
            else:
                raise Error(f"unknown variable or query {n}")
        precedence = {"+": 1, "-":1, "*":2, "%":2}
        while precedence.get(self.peek(), -1) >= min_prec:
            op = self.pop()
            self.push()
            self.expr(precedence[op]+1)
            self.pop_to("x9")
            if op == "%":
                self.emit("cbz w0,Lvs_fail", "udiv w10,w9,w0", "msub w0,w10,w0,w9")
            else:
                self.emit(f"{ {'+':'add','-':'sub','*':'mul'}[op]} w0,w9,w0")

    def table_name(self):
        if self.name() != self.table:
            raise Error("unknown state table")

    def index(self):
        self.table_name()
        self.expect("[")
        self.expr()
        self.expect("]")

    def print_stmt(self):
        self.expect("print")
        self.expect("(")
        self.expr()
        self.expect(")")
        self.emit("bl Lvs_print", "cbnz w0,Lvs_fail")

    def stmt(self):
        t = self.peek()
        if t == "let":
            self.pop()
            n = self.name()
            if n in self.variables or n in self.queries or n == self.table:
                raise Error(f"duplicate variable {n}")
            self.expect("=")
            self.expr()
            self.variables[n] = self.slot()
            self.store(self.variables[n])
        elif t == "for":
            self.pop()
            n = self.name()
            if n in self.variables or n in self.queries or n == self.table:
                raise Error(f"duplicate loop variable {n}")
            self.expect("in")
            self.expr()
            start_slots = self.slots
            index = self.slot()
            self.variables[n] = index
            self.store(index)
            self.expect("..")
            self.expr()
            end = self.slot()
            self.store(end)
            self.expect("{")
            begin, done = self.label(), self.label()
            self.emit(begin+":")
            self.load(index, "w9")
            self.load(end, "w10")
            self.emit("cmp w9,w10", f"b.hs {done}")
            self.depth += 1
            old_vars = dict(self.variables)
            while self.peek() != "}":
                self.stmt()
            self.depth -= 1
            self.expect("}")
            self.load(index)
            self.emit("add w0,w0,#1")
            self.store(index)
            self.emit(f"b {begin}", done+":")
            self.variables = old_vars
            del self.variables[n]
            self.slots = start_slots
        elif t == "seed":
            self.pop()
            self.expr()
            self.emit("mov w1,w0")
            self.addr("x0","Lvs_mt")
            self.call("void_a64_state_seed")
        elif t == "print":
            self.print_stmt()
        elif t == "batch":
            self.pop()
            self.expr()
            count = self.slot()
            self.store(count)
            loop, end = self.label(), self.label()
            self.emit(loop+":")
            self.load(count)
            self.emit(f"cbz w0,{end}")
            self.print_stmt()
            self.load(count)
            self.emit("sub w0,w0,#1")
            self.store(count)
            self.emit(f"b {loop}",end+":")
            self.slots -= 1
        elif t == "put":
            self.pop()
            self.index()
            self.push()
            self.expect("=")
            self.expect("(")
            for i in range(len(self.fields)):
                if i:
                    self.expect(",")
                self.expr()
                self.emit(f"str w0,[x29,#{544+i*4}]")
            self.expect(")")
            self.pop_to("x1")
            self.emit("mov x0,x19","add x2,x29,#544")
            self.checked("void_a64_state_put")
        elif t == "delete":
            self.pop()
            self.index()
            self.emit("mov w1,w0","mov x0,x19")
            self.checked("void_a64_state_delete")
        elif t == "each":
            self.pop()
            self.table_name()
            self.expect(".")
            dst = self.field()
            self.expect("+=")
            src = self.field()
            if any(dst in (group,tie) for group,score,tie,order,groups in self.desc):
                raise Error("each cannot mutate query group/tie fields")
            self.emit("mov x0,x19")
            self.imm("w1",dst)
            self.imm("w2",src)
            self.checked("void_a64_state_each")
        elif t == "dump":
            self.pop()
            self.table_name()
            if self.peek() != "<eof>" or self.depth:
                raise Error("dump must terminate the program")
            self.emit("mov x0,x19")
            self.addr("x1","Lvs_dump")
            self.emit("mov x2,#0")
            self.checked("void_a64_state_dump")
        elif t == self.table:
            self.index()
            self.push()
            self.expect(".")
            field = self.field()
            self.expect("=")
            self.expr()
            self.emit("mov w3,w0")
            self.pop_to("x1")
            self.emit("mov x0,x19")
            self.imm("w2",field)
            self.checked("void_a64_state_update")
        elif t in self.variables:
            n = self.pop()
            self.expect("=")
            self.expr()
            self.store(self.variables[n])
        else:
            raise Error(f"unsupported state statement {t!r}")

    def compile(self):
        self.expect("state")
        self.table = self.name()
        self.expect("(")
        while True:
            n = self.name()
            if n in self.fields or len(self.fields) == 16:
                raise Error("duplicate or excessive state fields")
            self.fields[n] = len(self.fields)
            if self.peek() != ",":
                break
            self.pop()
        self.expect(")")
        while self.peek() == "query":
            self.pop()
            n = self.name()
            if n in self.queries or n == self.table or len(self.queries) == 8:
                raise Error("duplicate or excessive queries")
            self.queries[n] = len(self.queries)
            self.expect("=")
            op = self.pop()
            if op not in ("min","max"):
                raise Error("expected min/max")
            self.expect("(")
            score = self.field()
            self.expect(")")
            self.expect("by")
            group = self.field()
            self.expect("[")
            groups = self.number()
            if not 1 <= groups <= 4095:
                raise Error("invalid group count")
            self.expect("]")
            self.expect("tie")
            tie = self.field()
            self.desc.append((group,score,tie,int(op=="max"),groups))
            if self.peek() == "plan":
                self.pop()
                plan = self.pop()
                if plan not in ("flat","blocks") or plan == "blocks" and groups != 1:
                    raise Error("invalid query plan")
                if plan == "blocks":
                    self.block_plans += 1
        if self.block_plans and len(self.desc) != 1:
            raise Error("blocks plan requires a single query")
        if not self.desc:
            raise Error("state requires a query")
        cap = 131072
        size = 192 + cap + 4*cap*len(self.fields) + 1593344
        self.emit(PREFIX, ".text", ".p2align 2", ".globl FN(main)", "FN(main):",
                  "sub sp,sp,#640", "stp x29,x30,[sp]", "mov x29,sp", "str x19,[sp,#16]")
        self.addr("x19","Lvs_table")
        self.imm("w0",cap)
        self.imm("w1",len(self.fields))
        self.call("void_a64_state_size")
        self.emit("cbz x0,Lvs_fail")
        self.imm("w1",size)
        self.emit("cmp x0,x1","b.hi Lvs_fail","mov x0,x19")
        self.imm("w1",size)
        self.imm("w2",cap)
        self.imm("w3",len(self.fields))
        self.addr("x4","Lvs_queries")
        self.imm("w5",len(self.desc))
        self.checked("void_a64_state_init")
        # Existing dialect defaults to seed 5489 (see native parser).
        self.imm("w1",5489)
        self.addr("x0","Lvs_mt")
        self.call("void_a64_state_seed")
        while self.peek() != "<eof>":
            self.stmt()
        self.emit("mov w0,#0","b Lvs_exit","Lvs_fail:","mov w0,#1","Lvs_exit:",
                  "mov sp,x29","ldr x19,[sp,#16]","ldp x29,x30,[sp]","add sp,sp,#640","ret",
                  HELPERS, ".data", ".p2align 2","Lvs_queries:")
        for d in self.desc:
            self.emit(".long "+",".join(map(str,d)))
        self.emit(".bss",".p2align 4", "Lvs_table:",f".space {size}",".p2align 2","Lvs_mt:",".space 2500",
                  '#include "state_runtime.S"')
        return "\n".join(self.code)+"\n"

PREFIX = """#if defined(__APPLE__)
#define FN(n) _##n
.macro ADDR reg,sym
adrp \\reg,\\sym@PAGE
add \\reg,\\reg,\\sym@PAGEOFF
.endm
#else
#define FN(n) n
.macro ADDR reg,sym
adrp \\reg,\\sym
add \\reg,\\reg,:lo12:\\sym
.endm
#endif"""

HELPERS = """// Native u32 output, no varargs ABI and no generated C.
Lvs_print:
stp x29,x30,[sp,#-64]!
add x1,sp,#63
mov w9,#10
strb w9,[x1]
mov w10,#1
Lvs_print_digit:
udiv w11,w0,w9
msub w12,w11,w9,w0
add w12,w12,#48
strb w12,[x1,#-1]!
add w10,w10,#1
mov w0,w11
cbnz w0,Lvs_print_digit
str x1,[sp,#16]
str w10,[sp,#24]
Lvs_write:
mov w0,#1
ldr x1,[sp,#16]
ldr w2,[sp,#24]
bl FN(write)
cmp x0,#0
b.le Lvs_write_fail
ldr w10,[sp,#24]
cmp w0,w10
b.hi Lvs_write_fail
b.eq Lvs_write_ok
sub w10,w10,w0
str w10,[sp,#24]
ldr x11,[sp,#16]
add x11,x11,x0
str x11,[sp,#16]
b Lvs_write
Lvs_write_fail:
mov w0,#1
b Lvs_write_exit
Lvs_write_ok:
mov w0,#0
Lvs_write_exit:
ldp x29,x30,[sp],#64
ret
// Dump prints each field on its own line, ordered by slot and field.
Lvs_dump:
stp x29,x30,[sp,#-48]!
stp x19,x20,[sp,#16]
str x21,[sp,#32]
mov x19,x2
mov w20,w3
mov w21,#0
Lvs_dump_next:
cmp w21,w20
b.hs Lvs_dump_done
ldr w0,[x19,w21,uxtw #2]
bl Lvs_print
cbnz w0,Lvs_dump_exit
add w21,w21,#1
b Lvs_dump_next
Lvs_dump_done:
mov w0,#0
Lvs_dump_exit:
ldr x21,[sp,#32]
ldp x19,x20,[sp,#16]
ldp x29,x30,[sp],#48
ret
"""

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("source", type=Path)
    p.add_argument("output", type=Path)
    args = p.parse_args()
    try:
        assembly = Compiler(args.source.read_text(encoding="utf8")).compile()
        args.output.write_text(assembly,encoding="utf8")
    except (Error, OSError, UnicodeError, RecursionError) as e:
        print(f"voidc ARM64 state: {e}",file=sys.stderr)
        return 1
    return 0

if __name__ == "__main__":
    sys.exit(main())
