# Performance implementation status

The benchmark protocol and measured samples live in `bench/`. No additional mandatory performance or goal gate is enabled. Baseline and final measurements use the same workloads and 20 wall-clock samples; installation mode skips source-development scans.

| Phase | Implemented paths | Scope / remaining work |
|---|---|---|
| 0 | Six reproducible Void workloads, Rust and Go references, JSON and Markdown reports | Timings are measurements; no forced CI threshold. |
| 1 | Prelinked runtime objects for both architectures and thread modes on macOS; installed launch script skips compiler source scans; npm postinstall links directly to shell | Linux builds the host runtime and target ELF objects at installation. |
| 2 | Fused bootstrap compiler/lower; in-memory assembler stream; a single `cc` for ordinary single-source executable fallback | Mixed-language and project/linkage modes retain the existing paths. |
| 3 | Single-definition value IR with explicit control flow and phi edge copies, constant folding, identities/copy coalescing, local GVN, DCE, preserved homes and call-aware linear scan/spills; both Unix architectures; `--O0` comparison | Unsupported routines (including complex types, region promotion and additional ABI forms) use the original emitter. The PE generator remains the original backend. |
| 4 | CFG basic blocks, immediate-dominator tree and natural back edges; pure scalar LICM in ordinary and nested loops, power-of-two stride strength reduction, counted reductions with invariant bounds, captured value promotion, four packed accumulators, signed tails and range-proven vector loads on NEON/SSE2 | LICM follows the lowered structured CFG; heap alias analysis and induction transformations are restricted to the implemented safe forms. |
| 5 | Lazy Unix pool of CPU count minus one, SPSC depth-one mailboxes, futex / `__ulock_wait`, shutdown with `atexit`, fixed stack pending slots | Windows retains its existing implementation. Cold process startup includes pool creation; the warmed dispatch comparison isolates repeated work. |
| 6 | A genuine native ARM64 checked-VIR parser and native lower, self-compiled through the allocating backend; ARM64 macro instruction encoder; executable Mach-O templates including threaded variants, lazy libSystem imports and CodeDirectory SHA-256 rehash; Mach-O and ELF64 multi-object static relocation, layout and executable generation | The native parser handles legacy inferred and strict typed functions, standard and relative imports, generic functions and structs, traits, impls and operator methods, callbacks and captured closures, arrays/maps/tuples/slices, fixed-width types, pointers, structs/unions, enums and match patterns, async/await, and common builtin operations. The six benchmarks use the native frontend and direct linker. Not-yet-ported syntax, including some network cases, uses the original parser; State has a separate native ARM64 frontend but its VSI machine host and assembly packaging still use the existing tools. Direct Mach-O supports threaded programs, libSystem imports and ordinary mixed object programs; static ELF supports ordinary multi-object linking. Archives, full dynamic ELF and arbitrary object/grammar forms remain outside this implementation. |

## Reproduced measurements on Apple Silicon (20-run medians)

| Workload | Phase 0 | Latest installed matrix | Improvement |
|---|---:|---:|---:|
| Cold hello compile | 141.947 ms | 10.001 ms | 14.2× |
| Hot hello compile | 143.882 ms | 9.709 ms | 14.8× |
| Process startup / hello | 1.461 ms | 0.782 ms | 1.9× |
| Prime count (N=100) | 1.114 ms | 0.788 ms | 1.4× |
| Sieve (N=10M) | 228.985 ms | 77.239 ms | 3.0× |
| Integer serial reduction (20M) | 27.328 ms | 3.805 ms | 7.2× |
| Integer parallel reduction (4×5M) | 7.825 ms | 1.955 ms | 4.0× |
| 1,000 warmed 4-shard calls | 29.479 ms | 2.632 ms | 11.2× (before direct threaded linking) |

The subsequently self-compiled optimized native host produced the same assembly as the original native O0 host on the four core cases and measured 8.123 ms cold / 7.896 ms hot. The final installed comparison measured Rust parallel reduction at 1.693 ms and Go at 2.897 ms, using the same non-closed-form calculation. The Void result is within 15.5% of Rust on this workload. These are medians, not worst-case latency guarantees or general claims across language programs.

## Native path

```sh
VOID_NATIVE_LINK_TRACE=1 scripts/voidc build bench/cases/hello.void -o build/hello
VOID_NATIVE_LINK_TRACE=1 scripts/voidc build --target=linux --arch=arm64 bench/cases/hello.void -o build/hello-linux
```

On Apple Silicon, `Native ARM64 compiler host: checked VIR` and `Native ARM64 linker: Mach-O` or `ELF` establish the direct path. `VOID_BOOTSTRAP_HOST=1` selects the original frontend for comparison, `VOID_SYSTEM_LINK=1` selects the system driver for comparison, and `--O0` selects the original ordinary backend. Unsupported syntax is handed to the original full parser; unsupported native-link instruction forms remain on the system driver where available.

## Observed compatibility

- Original behavior suite: 170 passed, 0 failed, 1 existing opt-in TLS case skipped.
- Native Unix/State adapters, forced ARM64 State differential and the independent `64_native_state.void` project passed.
- New ordinary native parser diagnostic: 19 legacy inferred-type E2E cases matched; the additional vector case was repaired and matched on both ARM64 and x86-64 with optimized and O0 code. Twelve more legacy function, scope and string cases were directly compiled with the expanded native frontend and matched their original expectations. The native frontend was subsequently expanded and tested on 103 deterministic existing fixtures.
- The local npm tarball installed offline into an isolated directory, replaced its bin link with the shell launcher, and compiled and executed signed ARM64 hello natively; no package was published.
- Direct Mach-O code signatures were verified with the system verifier. The new static AArch64 ELF hello/primes first executed under a local instruction emulator. Subsequently, four exact checksum-verified ELF executables (hello, primes 100, serial reduction, sieve 10M) generated via the actual native parser and linker ran successfully on Debian Linux under QEMU 10.0.13, with outputs `hello, void`, `25`, `202067755460992`, and `664579`. No hosted GitHub CI or physical Linux ARM64 test was triggered.

- The expanded native parser and linker produced outputs matching the existing float, array, map, struct and simple enum examples. Native threaded linking ran 3,000 worker tasks on three distinct worker threads and measured about 1.5–1.6 ms for 1,000 warmed calls in the direct native build.
- Native Mach-O object linking was exercised with two Void files and with a Void plus C object including global data, pointer relocations and an external libc symbol. Native static ELF multi-object output ran on Debian Linux QEMU 10.0.13 for both forms (42 each); the regular LICM fixture emitted directly to ELF also ran with identical 2952 and 0 output.
- The linker now branches explicitly from its payload entry to main, regardless of the order of declarations. The async/await regression reproducer returned 42. The entire existing Unix regression and the independent State project passed again after this correction.

- The new basic-block immediate-dominator analysis recognizes the real structured loop latch/header relation. Ordinary nested-loop LICM is verified against O0 on ARM64 and x86-64 with output 2952 and 0; the generated assembly places repeated invariant arithmetic before the header. The fixture is retained in compiler/tests/arm64/licm_general.void.
- A broader native frontend diagnostic matched the existing accepted ordinary integer/function/control-flow/string/float/map/struct/enum cases; the large recursive memoization fixture timed out on the Unix native backend, unlike the specialized PE backend. The full original PE/emulator behavior suite remained 170 passed, 0 failed, 1 skipped. Legacy array mutation and match syntax, plus native async/await, were subsequently proven through the native host/linker.

- A fresh local npm tarball installed offline, compiled the full native threaded parallel-reduction benchmark, verified its signature, and printed 202067755460992. Nothing was published.

- Latest regression: 103 deterministic fixtures compiled through both native ARM64 frontend and native Mach-O linker and matched the original expected output; original PE emulator suite 170 passed, zero failed, one existing opt-in TLS skipped. The Unix suite and independent 64_native_state.void project both passed. The old pure affine loop and two-lag recursive optimizations now compose transitions by powers of two in the Unix lower on both architectures; the large original 67_memo_effects and 72_affine fixtures completed and matched exactly on ARM64 and x86-64. The stateful recursive function remains an ordinary effectful call.

- The dedicated State frontend now has a native Apple Silicon I/O/serialization implementation. The macOS State compiler is a signed universal binary (ARM64 and x86-64); 22 State fixtures were compared in four modes (assembly, object, VSI, VSI object), yielding 88 identical output/exit-code pairs. The existing native State frontend script passed with the universal host. The dedicated VSI encoder/packaging remains separate.
