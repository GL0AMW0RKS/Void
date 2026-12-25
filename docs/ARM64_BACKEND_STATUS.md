# ARM64 State backend implementation and verification

This document records the local ARM64 backend work on the 1.1.0 development
checkout (initial HEAD `5a51853`). It distinguishes tested implementation
from pending architectural work. It is not a release declaration.

## Run the regression suite

```sh
bash scripts/check_state_arm64.sh
VOID_STATE_MACHINE_IR=1 VOID_ARM64_FULL_DIFF=1 bash compiler/tests/arm64/check_native_state_frontend.sh
bash scripts/check_lower_abi.sh arm64 x86_64
bash scripts/check_unix.sh
python3 tools/emu/run_tests.py --nasm nasm
python3 tools/emu/check_linux.py
```

On Apple Silicon, the x86-64 NASM bootstrap runs under Rosetta; emitted
ARM64 executables run on the native CPU. On Linux x86-64, ARM64 object
and cross/QEMU tests need clang, the AArch64 GCC cross toolchain, and
qemu-user. A native Linux ARM64 CI runner runs the standalone runtime and
format tests. The GitHub workflow has been updated locally; its remote
result is not established until it is actually run.

## Status by subsystem

| Feature | Status | Notes |
| --- | --- | --- |
| Basic instruction encoder / dynamic emitter | Tested | Instruction and capacity tests, including rejection. |
| Local branch relocation | Tested | Forward, backward, conditional and bounds checks. |
| IR builder / CFG | Tested | Fixed-size checked records and native generated CFG execution. |
| Liveness / allocation / spill-reload | Tested | Conservative 64-register, up-to-256-block implementation, allocated codegen and compact leaf frames. |
| AAPCS64 | Tested supported fixed and promoted variadic ABI | Integer/pointer/F32/F64, GP/HFA/HVA1–4, by-value aggregate classification/copy, 128-bit vectors, X8 indirect results and dynamic promoted scalar va_list. General unsupported ABI families remain below. |
| External symbol relocation | Tested supported forms | Explicit IR external calls produce CALL26 fixups; object packager supports branch and page address relocations. Not arbitrary source-level import lowering. |
| IR optimizer | Tested supported pure ops | Local constant folding/propagation for wrapping arithmetic, bitwise operations, unsigned comparisons and u32 truncation; branch folding and dead constant elimination. Effect-aware validation retains all memory/call effects, validates ABI and lane sequencing, and rejects malformed or unknown future IR before mutation. |
| State table SoA / runtime | Tested | Bounds, live bitmap, u32 wrapping, put/update/delete, grouped query, each/dump. |
| Group / Fold / Scatter / Stream | Tested baseline and guarded source paths | Grouped reduction, native RNG, ordered updates and proven fold/stream/scatter pattern lowering. Full optimized x86 planner is not ported. |
| Drift / Tune / Virtual | Tested guarded subset | Observer-free fused drift, epoch/indexed packed winners, membership repair, affine proof and lazy coefficients, guarded modular affine extrema/tie reduction. Full adaptive JIT tuning and arbitrary analytical transforms remain open. |
| Mach-O / ELF | Tested generation | Direct multi-symbol Mach-O/ELF object serialization, native Mach-O executable link, direct freestanding ELF executable. ELF text relocation and external/data calls execute under AArch64 QEMU; physical Linux still requires a runner. |
| NEON | Tested | Static/dynamic encoding, vector sum/min/max, group query and vectorized State each/drift, with scalar tails. Not a general automatic vectorizer. |
| State source parser and CLI | Tested supported source grammar | Native Void/NASM source to optimized VSI machine code via default route; input/feed/workspace and reentrant objects; explicit compatibility fallback at capacity limit. |
| Old C test migration | Tested | Five legacy host/native harnesses have NASM or AArch64 assembly equivalents; original tests retained as independent cross-checks. |
| Cross-architecture differential | Tested locally | Apple Silicon native ARM64 versus x86-64; large original examples and randomized source/IR checks. |
| Full regression and CI | Local tests; CI configured | Local macOS and old emulator tests passed. GitHub Linux/Windows/macOS remote jobs have not been run from this uncommitted checkout. |

## Compiler routes and limitations

The native State frontend is compiled from Void and NASM. Supported State
source lowers to checked VSI records, an effect-aware optimizer and the
register-allocated dynamic ARM64 machine-code selector. A relocation-aware
entry/runtime wrapper uses the platform assembler/linker; an explicit
compatible assembly route remains available at capacity limits or by
opt-out. The same low-level pipeline is exposed by `scripts/voidc state-ir`.
No Python or C implementation has been added to the production compiler
trees. Python reference adapters are isolated under `tools/experimental`
and are opt-in; Python and C test fixtures are not compiler dependencies.

The State runtime documentation describes the ABI, layout and guarded
optimizations: [STATE_RUNTIME.md](../compiler/state/arm64/STATE_RUNTIME.md).
The State IR selector covers the fixed scalar, ordinary aggregate, HFA/HVA
and short-vector forms plus promoted scalar variadics and its dynamic
cursor. System va_list interoperability/va_copy, aggregate/vector
variadics, scalable SVE/SME, over-aligned and non-trivial types are not
claimed. See [ABI layout contracts](../compiler/state/arm64/ABI_LAYOUT.md).
The separate general VIR/native lowerer has its own ABI coverage.

## Local evidence

- ARM64 register allocation, spill/reload, branching and call frames:
  native tests passed, including parameters in registers and on the stack.
- 96 randomized baseline IR programs and 238 additional scalar cases:
  native execution matched independent unsigned integer oracles.
- ARM64 and x86-64 source execution matched 32 seeded randomized State
  programs and the original queue, pools, permuted, irregular, shapes,
  phases and world examples byte for byte. The world output was 3,840,116
  bytes, SHA-256 `72cdc4024b884a41e8a576042704366ddafacca1a3b750fef1f5367e5f366ecb`.
- 10,000 randomized state operations and 4,000 MT19937 draws passed the
  reference comparisons, as did bounds, cache invalidation and generation rollover, virtual and
  drift tests.
- The old end-to-end compiler suite reported **170 passed, 0 failed, 1
  skipped**. The skipped test is the opt-in live TLS test.
- Original Unix and lower ABI tests and the Linux ELF emulator suite passed
  on the Mac. The native Linux host is not available locally.

A temporary source tar/zip was validated with the existing verified installer
templates, and an npm dry-run confirmed inclusion of the frontend and its
build inputs. Main does not contain the old root installer templates;
`scripts/package.sh` accepts an explicit `VOID_INSTALLER_TEMPLATE_DIR` rather
than restoring deleted files.

No commit, push, tag or release has been performed.

## Stage 9: native source, ABI, object generation and adaptive State indexing

The continued local work substantially expands the earlier stage.

- Source State bodies now lower to checked VSI records, run the
  effect-aware optimizer, emit register-allocated ARM64 machine words,
  and integrate relocations into the native entry/runtime wrapper. All
  supported State constructs, including guarded Fold/Stream/Scatter and
  Drift/Virtual patterns, can use the machine-code path. The retained
  assembly path is an explicit compatibility route for size/capacity
  limits or an explicit opt-out; malformed source or backend errors are
  not silently retried as assembly.
- The native object writer serializes ELF64 and Mach-O ARM64 headers,
  symbol/string tables and text relocations directly in NASM binary data
  output, including multiple specified text exports. Hosted Mach-O
  executable links still use the platform linker and SDK.
- Fixed C ABI handling now includes HFA3/HFA4 (float/double), automatic
  incoming and outgoing ordinary aggregate/HFA classification, aligned
  private by-value copies for large aggregates, 128-bit short vectors,
  HVA1–4 short-vector aggregates, and promoted GP/F64 fixed-known
  and dynamic va_list scalar variadic argument sequences for both
  Darwin and ELF. See [ABI_LAYOUT.md](../compiler/state/arm64/ABI_LAYOUT.md)
  for the actual record contract, limits and unsupported type families.
- The IR optimizer retains calls, stores, trapping loads and argument
  order, checks operand domains, CFG and result-lane consistency, and
  folds/removes only safe pure values. External relocation offsets are
  generated from final optimized machine code.
- State queries now have warm adaptive packed-winner maintenance,
  per-group membership index and local repair for a guarded query
  shape, dense NEON grouping, and exact modular-affine extrema/tie
  reduction on guarded dense virtual columns. This is not a claim of
  identical arbitrary x86 JIT tuning or general sparse analytic folding.
- The CFG backend maintains backward compatibility with 64-block
  workspace/mask records and supports an extended block table (up to
  256) with two explicit successor IDs. The frontend reuses virtual
  registers and still rejects unsupported capacities. Consult the
  tests for precise limits; virtual-register bitsets remain bounded.
- Concurrent bootstrap builds stage ELF/Mach-O host binaries in
  same-filesystem temporary paths, then atomically rename complete
  binaries; a parallel consumer regression verifies valid compilation
  while two builds are running.
- CI now checks out the exact triggering commit, including PR merge refs
  and SHA-256 repositories, and transfers actual ARM64 State source/feed
  objects with an independently generated x86 stdout oracle to the
  native Linux ARM64 job. Remote CI still requires an actual remote run.

Preliminary Stage 9 native tests passed on Apple Silicon for HFA, automatic
ABI parameter classification, vector and fixed-known variadic calls,
dynamic State source, effect-aware optimizer, native object linking,
membership index (18,000 randomized operations), NEON dense grouping
(11,760 oracle comparisons), and modular affine reduction (2,500 randomized
plus structured cases). The specific isolated 32,768-row/64-group workload
with 2,048 updates and paired queries measured 75.840 ms vs 1.664 ms
median comparing epoch-only to membership repair (45.58x for that
isolated benchmark only; identical output). It is not an overall
compiler or language speedup claim.

The earlier stable Stage 8 source was independently compiled and executed
on a Debian Linux x86-64 host with AArch64 cross-GCC and QEMU, including
the full original large State examples, source and IR differentials,
native State runtime, ELF objects and old x86 emulator suite. The new
direct ELF serializer layout was also independently linked and executed
on that Linux/QEMU setup for multiple symbols, external calls and data
relocations. Final integrated Stage 9 verification is recorded separately
once the stable checkout has passed; physical Linux ARM64 and remote
GitHub CI are not inferred from QEMU. No version bump, commit, push or
release was done.

### Stage 9 integrated local / cross-platform evidence

The full macOS ARM64 regression exited successfully, including forced VSI
for all seven original large State programs, the reentrant input/workspace
ABI, explicit over-capacity rejection and announced compatibility fallback,
82-block source control flow and 100 lexical slots. The original Unix and
lower ABI checks passed, and the original E2E suite exited successfully:
170 passed, 0 failed, 1 opt-in TLS case skipped.

The stable Stage 9 source snapshot was independently transferred and hash
verified in a Debian Linux x86-64 environment. AArch64 GCC/Clang and QEMU
executed the new actual ELF ABI oracles (including automatic aggregate
parameters, HFA/HVA, short vectors, dynamic promoted variadic cursor),
96 randomized IR and 238 scalar cases, 64/65/97/256-block native code,
32 forced-machine State source differentials, all seven original large
State programs, the input/feed/workspace ABI, effect preservation and
final CALL26 relocations, membership/index/NEON/modular-affine tests,
and the cross-compiled CI State source/feed artifact against a complete
x86 stdout oracle. The old Linux x86 E2E, native Unix and ELF emulator
suites also passed. These are native Apple Silicon and real Linux
user-mode AArch64 QEMU results; no physical Linux ARM64 or remote
GitHub Actions run is claimed.

The final isolated source tar/zip built and passed archive integrity and
required-payload checks; npm dry-run passed. The CI checkout algorithm
was tested against local SHA-1 and SHA-256 fixture repositories, including
a pull-request merge ref. No changes were committed, pushed or published.

Final integrated Debian x86-64/AArch64 QEMU `scripts/check_state_arm64.sh`
exited 0 with no skip/fail entries on the hash-verified final Stage 9
source snapshot. The forced full source suite, independent artifact
emit/run-qemu, experimental source suite, old 170/0/1 E2E, native Unix
and Linux ELF regression all exited 0. No repository code changes were
needed in the Linux workspace (only its disposable relocated toolchain
sysroot wrapper was configured).

## Ordinary-language performance work

The subsequent compile-chain and ordinary integer/vector work is documented in [PERFORMANCE_IMPLEMENTATION.md](PERFORMANCE_IMPLEMENTATION.md), separately from the State backend.
