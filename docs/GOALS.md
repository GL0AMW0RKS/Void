# Void Goal Registry (GOALS)

> This document is the authoritative source of project goals for the entire repository. All task cards, ADRs, tests, benchmarks, and commits must reference the goal IDs defined here.

## Status Legend

| Status | Definition |
|---|---|
| `MEASURED` | Reproducible measurement commands are available, and current results satisfy the acceptance criteria. |
| `PARTIAL` | Measurements are available, but identifiable gaps remain between current results and acceptance criteria. |
| `INFRA` | Measurement or verification infrastructure is available, but the goal itself has not been achieved. |
| `OPEN` | Neither measurements nor comparable acceptance criteria are available. |

## Goals

### G1 — Precise CPU Microarchitecture, Cache, TLB and Memory System Modeling

- **Original Objective**: A complete and error-free model of the target CPU microarchitecture, caches, TLBs, and memory system.
- **Acceptance Criteria**: A documented hardware model covering cache hierarchy, capacity, associativity, replacement policies, TLB hierarchy, page sizes, and memory bandwidth-latency curves, combined with empirical calibration. Acceptance requires cycle-count deviations for specified microbenchmarks to remain within defined thresholds.
- **Fundamental Limitations**: Hardware vendors do not disclose complete microarchitectural details, including internal prefetcher tables, DRAM refresh behavior, row buffers, DVFS, temperature effects, and SMT interference.
- **Implemented (Layer 1: Pipeline and Cache Model)**: `tools/emu/costmodel.py`
  - Frontend and instruction issue: `ISSUE_WIDTH = 4` uops/cycle.
  - Per-instruction uop counts and latency: manually maintained tables covering more than 46 mnemonics, including `idiv` = 10 uops/26 cycles and `imul` = 1 uop/3 cycles.
  - Dependency tracking: Capstone `regs_access()`, advancing execution according to register readiness.
  - Memory access: memory operands incur an additional L1 hit latency of 5 cycles, with load/store port pressure included.
  - Branches: successful branch prediction is assumed. This is an explicit modeling assumption, not a claim of zero error.
- **Measurement Command**: `./scripts/run_bench.sh` reports both instruction counts and modeled cycle counts.
- **Current Measurements**: `fib(22)` instruction ratio 2.77x / **cycle ratio 4.66x**; `div+mod` instruction ratio 1.57x / **cycle ratio 5.21x**.
- **Status**: `PARTIAL`.
- **Remaining Gaps**: No second-layer microbenchmark calibration, multilevel cache model, TLB model, prefetcher model, branch predictor model, or SMT/frequency effects.

### G2 — Unlimited Computing Power and Whole-Program Global Optimality

- **Original Objective**: Unlimited computational resources capable of solving whole-program global optimization problems without relying on local optimization or heuristics.
- **Acceptance Criteria**: Complete search over bounded programs and bounded input domains through superoptimization or bounded model checking. Results must include an optimality certificate, the explored search space, and explicit declarations of uncovered cases. Global optimality must not be claimed for unbounded cases.
- **Status**: `OPEN`.
- **Prerequisites**: A stable intermediate representation, which is currently unavailable, and formal semantic definitions from G3.

### G3 — Fully Reliable Formal Equivalence Verification

- **Original Objective**: Every transformation must preserve program semantics completely.
- **Acceptance Criteria**: Translation validation. Every compiler pass must produce an equivalence proof or an executable verification certificate. Unproven transformations must be disabled by default.
- **Status**: `OPEN`.
- **Current Limitations**: Existing behavioral regression tests and machine-code assertions do not constitute formal equivalence proofs.

### G4 — Zero Mandatory Language Semantic Overhead

- **Original Objective**: Introduce no mandatory overhead beyond C++, including mandatory garbage collection, dynamic typing, or bounds checking. Such features must be explicitly configurable.
- **Acceptance Criteria**:
  1. Default binaries contain no unwind tables.
  2. No garbage collection or mandatory runtime initialization.
  3. Safety features are explicitly configurable.
  4. Generated binaries do not link against third-party runtimes.
- **Status**: `PARTIAL`.
- **Current Progress**: Criteria 1, 2, and 4 have been satisfied. Generated binaries contain only three kernel imports and no CRT. See ADR-0002.
- **Remaining Gaps**: Safety feature switches are not yet available because the corresponding safety features have not been implemented.

### G5 — Hardware-Lower-Bound Runtime, Allocator, Synchronization, Strings and Containers

- **Original Objective**: Jointly optimize all relevant runtime components toward their hardware-imposed lower bounds.
- **Acceptance Criteria**: Given a workload trace, calculate the theoretical lower bound using roofline analysis or formal lower-bound proofs, then measure implementation performance relative to that bound.
- **Status**: `OPEN`.
- **Current Limitations**: The runtime contains only output and termination routines. Lower-bound calculations depend on G1.

### G6 — Minimal ABI, Stack, Exception and Debugging Overhead

- **Acceptance Criteria**: Enumerate every retained instruction and justify why removing it would change observable program behavior. Debug information must be disabled by default.
- **Status**: `PARTIAL`.
- **Current Progress**: Stack frames consist only of `push rbp`, `mov rbp,rsp`, `sub rsp,frame`, and `leave`. No SEH, unwind information, or debug information is generated.
- **Remaining Gaps**: Each function still reserves 32 bytes of shadow space as required by the Windows ABI.

### G7 — No Combinatorial Search Explosion

- **Acceptance Criteria**: Define compilation-time upper bounds, search-space sizes, timeout fallback behavior, and explicit declarations when optimality has not been proven.
- **Status**: `INFRA`.
- **Current Progress**: Compilation is currently single-pass and linear, with no search process. Search explosion is therefore avoided, but at the cost of limited optimization.

### G8 — Zero Model Bias, Prediction Error and Branch Blind Spots

- **Acceptance Criteria**: Estimate branch probabilities from execution profiles and provide confidence intervals. Compilation results must include profile coverage. Insufficient coverage must trigger conservative fallback strategies.
- **Status**: `OPEN`.
- **Current Limitations**: No profiling infrastructure is available.

### G9 — Fully Independent Implementation from Scratch

- **Original Objective**: Avoid relying on existing implementations. Independent implementation provides direct control over performance-critical components.
- **Acceptance Criteria**: Follow the three-layer dependency boundary defined in `docs/adr/0002-dependency-boundary.md`.
  - **L1 — Permitted**: Operating system ABI, including three kernel imports.
  - **L2 — Bootstrap Seeds**: `nasm` and `link.exe`. These must eventually be replaceable by independently implemented tools.
  - **L3 — Verification Dependencies**: `Unicorn`, `clang`, and `Python` are not included in delivered binaries. The measurement infrastructure itself is independently implemented.
- **Status**: `PARTIAL`.
- **Achieved**:
  - Generated binaries contain no CRT dependencies, including `msvcrt`, `libc`, or `ucrt`.
  - The runtime, PE headers, import tables, instruction encoder, test ELF linker, PE loader, and instruction-counting infrastructure are independently implemented.
- **Remaining Gaps**: `nasm` and `link.exe` remain bootstrap dependencies.

### G10 — Performance Superior to C++

- [In-process manually optimized comparison](../compiler/state/README.md#manual-comparison-within-the-same-process) separately measures elapsed time from function entry to output completion, including state allocation and release. Thresholds are calculated against the fastest of four C++ implementations.
- **Original Objective**: Ultimately achieve performance superior to C++.
- **Acceptance Criteria**: Divide the median execution time of manually optimized C++ by the median execution time of Void. The current research threshold is 10x. See the [state benchmarks](../compiler/state/README.md) for whole-process workloads. Simulated instruction counts are used to identify code-generation regressions.
- **Current Measurements**: In `scripts/run_bench.sh`, `fib(22)` is automatically transformed into a lookup table and executes 131 instructions, compared with 579904 instructions for the recursive C reference implementation. The Void instruction ratio for division and modulo is 1.76204, and the modeled cycle ratio is 3.17466.
- **Status**: `PARTIAL`.
- **Implemented Optimizations**:
  - Constant folding.
  - Constant-condition branch elimination.
  - Dead code elimination (DCE).
  - Read-modify-write optimization for `x = x ± const`.
  - Loop increment read-modify-write optimization.
  - Function-specific stack-frame zero initialization.
  - **Division strength reduction**: Positive integer constant divisors from 2 through INT64_MAX are supported through multiplier and shift search and verification. Dynamic divisors retain `idiv`.
  - **Register-stack expression evaluation**: Seven caller-saved registers are allocated according to expression nesting depth. Function calls, modulo operations, and excessively deep expression trees fall back to the stack-based evaluation path.
- **Incremental Computation**: Ordinary functions support interprocedural effect analysis, local caching, prefix reuse, summation grouped by equal arguments, bounded lookup tables, and interprocedural affine recurrence.
- **Manually Optimized Performance Acceptance**: `bash scripts/bench_incremental.sh --require-10x` selects the faster of two manually optimized lookup-table implementations for each group. The worst result during initial acceptance was 0.776x.
- **Runtime Search Acceptance**: Single-group extrema and multigroup bitmap scanning support native machine-code generation and reselection. The [six whole-program comparisons](../compiler/state/README.md#full-procedure-manual-adjustment-comparison) cover continuous table construction, known member intervals, and irregular scores. [Staged experiments](../compiler/state/README.md#batch-random-write-and-chunked-reconstruction) additionally cover batch writes and repair history, measuring all eleven manually optimized implementations. The seventh [equal-score key variation experiment](../compiler/state/README.md#data-form-switching-and-update-merging) measures switching between two candidate groups, update merging, and [wrapped arithmetic progression optimization](../compiler/state/README.md#find-the-extrema-of-the-wrapping-arithmetic-sequence). The [seven-group measurements](../compiler/state/README.md#seven-group-whole-program-comparison-2026-12-13-after-adding-coefficient-multiplexing) use `bash scripts/bench_state_hand.sh`. Each group must independently outperform its fastest manually optimized implementation by 10x. This requirement has not yet been satisfied.

### G11 — Simpler Syntax and Greater Usability

- **Original Objective**: Provide simpler syntax and more convenient usage.
- **Acceptance Criteria**:
  1. The number of core language statement categories must remain bounded by the P0 whitelist.
  2. Every language capability must have an executable test case.
  3. Rejected programs must produce human-readable diagnostics rather than generic compilation failures.
- **Measurement Commands**:
  - `./scripts/run_e2e_tests.sh`
  - `tools/emu/check_pe.py`
  - `tools/voidlink/check_link.py`
- **Current Measurements**: 68 test cases, consisting of 58 behavioral cases and 10 rejection cases; 11 diagnostics.
- **Status**: `PARTIAL`.

### G12 — Cross-Language Interoperability and Mixed-Language Compilation

- **Original Objective**: Support libraries written in most programming languages and allow multiple languages to be compiled into a single program.
- **Acceptance Criteria**:
  1. Declare and invoke external C ABI symbols through actual linking or importing.
  2. Link external static libraries into the same delivered artifact.
  3. Provide at least one end-to-end mixed-language test involving two languages.
- **Status**: `PARTIAL`.
- **Current Progress**: macOS and Linux x86-64 object files support bidirectional C ABI integer calls. Mixed-language tests allow C to call Void, which subsequently calls external functions from C archives. State programs can also export C entry points with output descriptors, and have been invoked by both C and C++ hosts. Final linking uses the system toolchain.
- **Documentation**: See [Platform Documentation](PLATFORMS.md) for reproduction commands and type restrictions.

## Remaining Work: Quantitative Assessment

> Data is based on the repository state as of 2026-12-09. Task estimates use the one-card-per-iteration granularity of `docs/TASKS`.
>
> These estimates indicate approximate workload magnitude and do not constitute scheduling commitments.

### Delivered and Undelivered Work

| Item | Count |
|---|---:|
| Delivered task cards (`DONE/`) | **55** |
| Pending task cards (`TODO/`) | **170** |
| Behavioral and rejection test cases | 70 |
| Machine-code optimization assertions | 9 |
| Historical goal status summary | `MEASURED` 0; `PARTIAL` 5 (the original snapshot lists six candidates: G1, G4, G6, G9, G10, G11); `INFRA` 1 (G7); `OPEN` 5 (G2, G3, G5, G8, G12) |

### Remaining Work by Goal and Dependencies

| Goal | Current State | Remaining Work | Dependencies | Estimated Cards |
|---|---|---|---|---:|
| G1 | Layer 1 model | Layer 2 calibration using microbenchmarks, multilevel caches, TLBs, prefetchers, branch predictors, SMT and frequency effects | None | 4–8 |
| G2 | Not implemented | Stable IR, bounded search, optimality certificates | G3 semantic definitions | 40–120 |
| G3 | Not implemented | Formal semantics using Coq/Lean, per-pass translation validation | Stable IR | 40–120 |
| G4 | No CRT or GC | Configurable safety features, bounds checking, optional GC | None | 6–12 |
| G5 | Output and termination routines | Allocator, strings, containers, synchronization primitives, lower-bound measurements for each | G1 Layer 2 | 30–80 |
| G6 | No unwind or debug information | Shadow-space justification and explicit zero-overhead exception design | None | 3–6 |
| G7 | Single-pass linear compilation | Search budgets and fallback annotations once search is introduced | G2 | Included in G2 |
| G8 | Not implemented | Profile collection, coverage reporting, conservative fallback | None | 8–16 |
| G9 | CRT-free binaries and independently generated PE files with 14 structural assertions | Independent linker, `voidas` assembler, self-hosting, optional raw syscalls | None specified | Linker: 10–16; assembler and self-hosting: 40–80 |
| G10 | Instruction ratios 1.86x/2.17x; cycle ratios 4.34x/4.06x | Register allocation for local variables and K values, add variants, inlining, cross-statement constant propagation | None | 8–16 |
| G11 | 70 test cases | P0 language completion (`VOID_LANGUAGE_1_0_SCOPE.md`): arrays, maps, tuples, `match`, enhanced `for`, error handling | Type-system expansion | 60–120 |
| G12 | Not implemented in this historical snapshot | `extern fn`, generalized import tables, actual C ABI linking, two-language integration tests | None | 12–24 |

### Workload Estimates

- **G9 + G10 + G12 + G1 Layer 2 only**: Establish independent implementation, performance, interoperability, and reliable measurement infrastructure. Approximately **60–130 task cards**.
- **Including P0 language completion (G11)**: Approximately **120–250 task cards** in total, consistent with the P0 estimate in `VOID_ESTIMATE.md`.
- **G2 and G3**: Bounded optimality and translation validation require approximately **40–120 task cards each**. Stable IR and formal semantics must be established first. These represent the deepest and most easily underestimated parts of the project.

### Objectives That Cannot Be Literally Completed

As discussed in the project vision, the following unrestricted objectives conflict with known theoretical or practical limitations:

- Error-free microarchitectural modeling.
- Unlimited computational power and global optimality.
- Unrestricted 100% formal proof guarantees.
- Zero model bias.

This document reformulates these objectives into bounded and decidable forms. **Only the reformulated objectives contribute to project completion.**

## Public Release Readiness

Historical release baseline: 2026-12-09.

> The sole release-completion definition is that an external user can obtain `voidc` and its documentation, write a real small-scale project in Void, compile it into an executable without runtime dependencies, and execute it successfully.

### Release Requirements and Current State

| Release Requirement | Current State | Remaining Gap |
|---|---|---|
| Out-of-the-box compilation | `scripts/assemble_win64.sh` and `link.exe`, with a hardcoded Visual Studio path | `dist/` packaging and automatic MSVC/llvm-lld discovery |
| Integers, arithmetic, control flow, functions | Available; 48 regression cases | None |
| Global and local variables | Available | Local variables still require repeated memory accesses |
| String values | Assignment and printing with runtime length calculation | Concatenation, comparison, length, slicing |
| Arrays and maps | Fixed-size arrays with bounds checking; integer maps using `map()`, `m[k]`, `len`, and `has` | Tuples and string keys |
| File I/O, command-line arguments, stdin | Unavailable in this historical baseline | Three kernel imports and runtime implementation |
| Floating-point support | Double-precision literals, arithmetic, comparisons, and printing with six-digit `%f` formatting | Conversion functions and mathematical library |
| Error handling | `ok`, `err`, `is_ok`, `err_code`, and `?` propagation encoded into eight-byte slots | `match` and errors carrying messages |
| Standard library | Unavailable | Independent containers, strings, and I/O implementations |
| Usable diagnostics | Eight diagnostics and exit codes | Line and column numbers, diagnostic suggestions |
| Self-hosting without NASM or link.exe | Unavailable | Independent linker and `voidas` assembler |
| Documentation | Internal documentation only | User manual and example collection |
| CI and release artifacts | Unavailable in this historical baseline | Build matrix and packaging scripts |

### Estimated Work Across Two Development Tracks

#### T1 — Public v0.1 Release

A language capable of supporting small projects, together with packaging and documentation.

| Component | Estimated Cards |
|---|---:|
| String length, slicing, and ordering comparisons; concatenation and equality/inequality already completed | 4–8 |
| Maps, tuples, configurable bounds checking; fixed-size arrays already completed | 4–8 |
| stdin and quoted arguments; file I/O and arguments already completed | 2–4 |
| ~~Floating-point conversions and mathematical functions~~ — Completed | 0 |
| Error types carrying messages, string and range patterns for `match`; basic `match` already completed | 3–6 |
| ~~`dist/` packaging~~ — Completed through `scripts/package.py` | 0 |
| ~~User documentation, example collection, and CI~~ — Completed | 0 |
| Hardening: division by zero, overflow semantics, additional diagnostics | 4–8 |
| **T1 Total Remaining** | **Approximately 15–33** |

#### T2 — Fully Independent Toolchain

The final state of G9.

| Component | Estimated Cards |
|---|---:|
| Independent linker; all five real object files verified, with multi-object merging remaining | 2–4 |
| `voidas` assembler: NASM subset implemented in Void | 25–45 |
| Self-hosting: rewrite the compiler in Void | 30–60 |
| **T2 Total** | **Approximately 65–120** |

### Overall Estimate

The historical estimate for public release readiness is approximately **46–79 task cards**, excluding self-hosting.

A fully independent toolchain requires an additional **65–120 task cards**.

Including the remaining P0 language requirements in `VOID_ESTIMATE.md`, bounded global optimization, and translation validation under G2 and G3, each estimated at 40–120 task cards, the overall project is estimated at approximately **200–400 task cards**.

## Relationship to the Project Vision

The project vision retains the reasoning behind the theoretical and practical limitations of the original objectives.

This document defines the corresponding **decidable objectives, acceptance criteria, and implementation statuses**.

If the two documents conflict, this document takes precedence.
