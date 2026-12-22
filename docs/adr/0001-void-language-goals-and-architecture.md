# ADR-0001: The Goals and Architectural Trade-offs of Void

- Status: Adopted
- Goals: G4, G6, G9, G10, G11, G12 (see `docs/GOALS.md`)
- Date: 2026-12-09
- Related: `docs/implementation_architecture.md`, `docs/TASKS/MULTILANG_ARCHITECTURE_OPTIONS.md`,
  `docs/TASKS/VOID_LANGUAGE_1_0_SCOPE.md`, `docs/CONTEXT.md`

## Background

Project Objectives (Clearly Defined by the Project Owner):

1. **The language and compiler are entirely written in assembly**—no C/C++ bootstrap layer, no scripting glue.
2. **Performance should be better than C++** (under the same algorithm and same input conditions).
3. **The grammar is simpler than C++**, making it less costly to learn and write.
4. **More Convenient to Use**: Single-file output, no runtime dependencies, few build commands.
5. **Can call libraries from most languages** and **supports mixing multiple languages in a single program**.

This ADR records how these goals are mapped onto the code structure, and which directions from the original document were **abandoned** as a result.

## Decision-making

### D1 Compiler = handwritten x86-64 assembly, directly generating machine code

Abandon the "Void → C translation + MSVC/GCC" route in `implementation_architecture.md` §2.4 and directly adopt
§5.2 'Directly Generating x64 Instructions':

- Front end: `compiler/parser.asm` (lexer + recursive descent + AST)
- Back end: `compiler/codegen.asm` (hand-written instruction encoding + relocation/import backpatching)
- Container: `compiler/pe.asm` (build PE32+ headers ourselves, without calling `link.exe`)

Saying the compiler is "written in assembly" is **literally true**, rather than writing the compiler in C and then claiming the language is implemented in assembly.

**Cost**: No ready-made optimizer, register allocator, or debug information; every new instruction added to the backend requires manual encoding.
Therefore, backend expansion must proceed with the granularity of 'get it working first, then optimize,' with small-step submissions, and each step must have executable validation.

### D2 Performance Caliber and Means

"Faster than C++" must be measurable, otherwise it's just a slogan. The **measurable criteria** used (subsequent benchmark details to be implemented):

| Dimension | Metric |
|------|------|
| Cold start | Process startup to first output (ms) |
| Pure computation | Integer loops, recursion, array traversal (relative to C++ `-O2` with the same algorithm) |
| Call overhead | Empty function calls / 4-argument calls (ns per call) |
| Artifact | EXE size, number of mapped pages |
| IO | Line-by-line output throughput |

Methods (in order):

1. **Zero runtime dependencies**: no CRT linkage, no GC, no runtime initialization; `main` is the entry point directly.
2. **One less layer of abstraction**: Instead of compiling each statement into a call to a runtime function, inline them wherever possible
   (`print` currently goes through `msvcrt`'s `printf` as a temporary measure; see D2-b).
3. **Register allocation**: the current codegen is a naive stack-machine style (expression results go through `rax`/the stack). To beat C++, it must switch to
   linear-scan allocation + constant folding + dead-code elimination (corresponding to `VOID_00038`/`VOID_00039`).
4. **SIMD / Branch Layout**: First handle in domains with clear benefits (strings, numeric loops).

D2-b (TODO): remove the `printf` dependency and switch to direct system calls / a self-written integer-to-string routine. This is a hard requirement of the "no dependencies" goal and also a major part of startup time.

### D3 Syntax Orientation: Minimalist, Single Style

Keep the design principles of `void_specification.md` (fewer symbols, fewer forms of expression) and explicitly **reject** adding redundant forms of expression for multi-paradigm compatibility:

- Functions use either `=>` or a `{ }` block, never both; do not support multiple definition forms side by side
- Control flow consists only of `if/else`, `while`, `for`, and `loop` (no `unless`, `do-while`, or similar variants)
- The syntax of subsequent generics/extensions must be determinable by the current recursive descent parser within a **single lookahead**.

The P0 list in `VOID_LANGUAGE_1_0_SCOPE.md` is the sole basis for the syntax boundary; higher-level syntax such as UI/HTTP/DB is considered **library binding**, not a language feature, in the long term.

### D4 Multilingual Interoperability: C ABI is the only FMI

Adopt **Scheme B** from `MULTILANG_ARCHITECTURE_OPTIONS.md`:

- All foreign modules (Rust / C / C++ / Zig / Go(cgo) / D) compiled into **static libraries that comply with the C ABI or
  relocatable object**, on the Void side only a call stub is generated.
- Struct layout, string ownership, error codes, and initialization order are written as contracts + ADRs in `compat/`.
- Languages with built-in runtimes (Go / Python / JVM) explicitly initialize graph access according to **Scheme D**,
  Package into a single deliverable according to **Plan E**.

**Abandon** "lowering every language to Void IR". The empty shells in `compiler/frontends/*.asm` remain as placeholders,
with their responsibility changed to 'restricted dialect + export table', no longer covering full language semantics.

### D5 Delivery Form: Single EXE Preferred

- Main path: `voidc app.void` → a single PE with no DLL dependencies (except system `msvcrt`, removed after D2-b).
- Multilingual module: Prefer static linking into the same PE.
- In case of conflicts (licenses, runtime conflicts): fall back to 'controlled directory + launcher', and record it in the ADR.

## Consequence

**Obtain**

- Target 1 literally established: there is no C/C++ source code in the warehouse participating in compiler construction.
- Backend is fully controllable: instruction selection, frame layout, and import tables are all decided by yourself, and the performance path has no black box.
- Small deliverables: no CRT, no GC.

**Effort / To give / To pay**

- Backend development is slower than 'translating to C'; every added feature requires handwritten coding and machine code-level verification.
- Platform expansion is expensive: currently only Windows PE is a real back end (see `CONTEXT.md`, limitation 3).
- Without an optimizer, 'faster than C++' can only be achieved by **reducing abstraction layers + having a thinner runtime**, and not through compiler optimizations.
- The complexity of multilingual mixed programming is concentrated in the coexistence of ABI/runtime, rather than in the languages themselves.

## Resolved (2026-12-09)

- **Static symbol area**: top-level names are placed in a reserved area at the end of `rodata` (the PE single section already has `MEM_WRITE`);
  Absolute addresses and string literals follow the same backpatching mechanism. Therefore, functions can read and write globals.
- **Stack-passed arguments**: 4 register arguments + 8 stack arguments (starting at `[rsp+32]`; the callee reads from `[rbp+48]`).

## Pending issue

2. Whether to introduce a middle-end IR (`compiler/void_ir.asm` already has an early prototype) to carry optimizations; without it, optimizations can only be local.
3. The C ABI inventory and header generation for `compat/` (`VOID_00025`) have not been started.
4. The comparison environment for performance benchmarks (compiler version, `-O2` flags, machine) has not been fixed, so "faster than C++" is
   currently indeterminate.
