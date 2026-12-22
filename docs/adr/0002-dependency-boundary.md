# ADR-0002: Dependency Boundaries—Only rely on the operating system, do not use any existing implementations

- Status: Adopted
- Goals: G9, G4, G6, G5 (see `docs/GOALS.md`)
- Date: 2026-12-09
- Related: `docs/adr/0001-void-language-goals-and-architecture.md`, `docs/VISION.md`, `docs/CONTEXT.md`

## Background

The project owner proposed: **not to borrow anything existing, write everything from scratch** — the reason is 'only by writing it yourself will you understand how'
Squeeze out extreme performance." This requirement must be translated into a determinable boundary, otherwise every discussion will degrade into
"Does it count as borrowing or not?"

## Boundary definition

Divided into three layers, only layer 1 is **allowed borrowing**, layer 2 is a **one-time seed**, and layer 3 **does not count as borrowing**.

### L1 Allowed: Operating System ABI

For a program to be scheduled by the operating system, to write to standard output, to exit, these **are not 'implementations', they are platform contracts**.
Changing the operating system is equivalent to changing the platform, which is not within the scope of 'writing it yourself'.

Therefore: the generated EXE only allows importing three types of system entry points—
`kernel32!GetStdHandle`, `kernel32!WriteFile`, and `kernel32!ExitProcess`.

**Acceptance**: `strings` on the artifact shows none of `msvcrt`, `libc`, `ucrt`, or `vcruntime`.

(To push further down to raw system calls, the next layer is `ntdll!NtWriteFile` or directly
`mov eax, <SSN>; syscall`; that belongs to a "more extreme boundary" and will be advanced as a separate step;
it does not affect the establishment of this boundary.)

### L2 One-time Seed: Turn the Assembler into Your Own Tool

The compiler source code itself is assembly; you must have an assembler first in order to produce the first binary. This is the **seed of bootstrapping**.
The standard practice is: **seeds are only used once, and afterwards linked through your own tools**.

Route:
1. Current: `nasm` is used only to turn `compiler/*.asm` into object files; **the artifact contains no nasm code**.
2. Next: write `voidas` in Void (a Void assembler, initially supporting the subset of mnemonics the compiler actually uses).
3. End state: `voidas` compiles `compiler/*.asm`, and `nasm` is removed from the build process. The seed is
   used only once, when 'rebuilding the toolchain from scratch'.

**Acceptance**: the repository contains a successful record of fully rebuilding `voidc.exe` without nasm.

### L3 is not considered borrowed: it only exists as a measurement tool in the development container

`Unicorn` (CPU emulator), `clang` (control-group compiler), and `Python` (test scripts) **do not enter any deliverable**;
they are used only for verification on the development machine. They measure our code, not our implementation.

But even at this level, it follows the principle of 'energy measures itself': the ELF linker for testing, the PE loader, instruction counting,
and system-call stubs are all written in this repository (`tools/emu/`), without introducing abstractions from a linker or emulation framework.

## Current list (2026-12-09)

| Dependency | Where it appears | Belongs to | Status |
|------|---------|------|------|
| `msvcrt!printf/getchar/exit` | Generated EXE | Borrowed implementation | **Removed** (replaced with our own runtime + kernel32) |
| `kernel32!GetStdHandle/WriteFile/ExitProcess` | Generated EXE | L1 platform | Allowed |
| `nasm` | Building the compiler | L2 seed | To be replaced by self-hosting |
| `link.exe` (MSVC) | Building the compiler | L2 seed | To be replaced by self-hosting (requires a self-written linker) |
| `Unicorn` | Testing | L3 tool | Allowed |
| `clang` | Benchmark control group | L3 tool | Allowed |
| `Python` | Test scripts | L3 tool | Allowed |

## Completed 'to borrow': owned runtime

The generated image now ships with its own runtime, all emitted by `compiler/codegen.asm` using the self-written instruction encoder:

| Routine | Purpose | Implementation notes |
|------|------|----------|
| `RT_WRITE(ptr, len)` | Write to standard output | `GetStdHandle(-11)` → `WriteFile(h, ptr, len, &written, NULL)` |
| `RT_PRINT_INT(value)` | Decimal integer | Our own divide-by-ten/remainder loop + negative-sign handling; the buffer is on the stack |
| `RT_EXIT(code)` | Terminate the process | `ExitProcess` |

**No more CRT, no more `printf`**: integer formatting is a few dozen of our own instructions, not a black-box call.
We also removed the debugging pause "Press any key to exit" (which borrowed the CRT's `getchar`).

Measured (`compiler/tests/e2e/01_print.void` artifact, 454 bytes):
`msvcrt.dll` **does not appear**; `kernel32.dll / GetStdHandle / WriteFile / ExitProcess` do appear.

## Why is this boundary necessary for 'squeezing performance'?

1. **Formatting cost is controllable**: `printf`'s `%lld` goes through generic varargs parsing; our own loop
   only performs decimal conversion. This corresponds directly to `VISION.md` #4 (no mandatory overhead).
2. **Calling convention controllable**: There is no need to reserve any convention for external functions beyond the 32-byte shadow space of Windows.
   There are also no extra stacks and save/restore operations "just to satisfy CRT".
3. **Measurable**: `tools/emu/` can already measure our code at the instruction level; after removing the CRT,
   the object of measurement for the first time **is 100% our code**.

## Consequence

- **Cost**: There are no ready-made formatting/float/environment variable/command-line parsing; all of these have to be written by yourself (this is the requirement in the first place).
- **Cost**: `link.exe` and `nasm` are still in the build chain, so "rebuilding from scratch" still depends on the seed for now.
- **Benefits**: There are no third-party runtimes in the deliverables; performance measurements are no longer polluted by external implementations;
  Every command can be traced back to our code generator.

## Next step (in order)

1. **Write our own linker**: remove `link.exe` from the build chain (we already construct PE headers ourselves; what remains is merging multiple
   `.obj` files and resolving relocations).
2. **The `voidas` assembler** (written in Void): replace `nasm` and complete L2 self-hosting.
3. **Raw system calls** (optional): replace the three `kernel32` entry points with `ntdll`/`syscall` to minimize the L1 boundary.
4. Continue extending the runtime: floating point, string formatting (without borrowing `sprintf`), environment variables, and argv parsing—
   all written by us, and likewise measured at the instruction level with `tools/emu/`.
