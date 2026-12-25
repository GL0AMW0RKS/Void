# Experimental ARM64 state source frontend

This opt-in **reference adapter** uses Python at build time only. It is not part of the native production compiler, and does not replace the x86 state parser or the architecture guard. It emits position-independent ARM64 assembly and links the assembly state runtime; there is no generated C or source interpreter in the resulting executable.

On Apple Silicon:
```sh
VOID_EXPERIMENTAL_ARM64_STATE=1 scripts/voidc build --arch=arm64 compiler/state/examples/ratings.void -o /tmp/ratings
/tmp/ratings
bash compiler/tests/arm64/check_state_frontend.sh
```

Supported source constructs: one state declaration, up to 16 u32 columns, up to eight min/max queries with grouped tie keys, put, indexed update, delete, scalar each, terminal dump, lexical variables, assignments, unsigned arithmetic, for loops, batch print, seed and MT19937 rand. Output uses decimal u32 values with one value per line. Query plan syntax is accepted but optimized drift/virtual/tuning policies are not automatically selected.

The experimental output is an executable or a standalone main object for external linking. It does not implement the existing reentrant state-object/feed/workspace ABI, input(), general-language mixing, or proof output. Unsupported syntax is rejected. A production-quality ARM64 state parser must reuse the native lexer and checked IR, and lower into the native instruction/relocation backend; this Python reference is not completion of that work.

## Native Void/NASM source subset

A separate native frontend has no Python compile-time dependency:
```sh
bash scripts/build_arm64_state_frontend.sh
scripts/voidc build --arch=arm64 compiler/state/examples/ratings.void -o /tmp/ratings
/tmp/ratings
bash compiler/tests/arm64/check_native_state_frontend.sh
```
The bootstrap compiler builds `compiler/state/arm64/state_frontend.void` with a bounded NASM I/O adapter. This route supports state declarations, min/max queries, u32 arithmetic, query expressions, lexical bindings, assignment, for loops, batch print, seed and MT19937 rand, put, indexed update, each, delete, print and terminal dump. Input is supported through object-mode `void_feed_NAME`, together with reentrant `void_run_NAME`, `void_bytes_NAME` and `void_work_NAME`; executable input is rejected. A statically observer-free single-each loop lowers to fused drift and runtime-checked affine virtualization. Exact paired-input and power-of-two random updates use guarded stream/scatter; reduction-only visibility programs use guarded packed-key fold. Unsupported syntax is rejected. The emitted assembly is native AArch64 and uses the same runtime; system clang performs final instruction assembly and linking. The native source route is the supported bootstrap-host default for standalone ARM64 State inputs; set `VOID_NATIVE_ARM64_STATE=0` for opt-out or `VOID_EXPERIMENTAL_ARM64_STATE=1` to select the experimental reference. The default native route now produces VSI records and dynamically emits ARM64 machine instructions for scalar and specialized State statements. The wrapper remains assembled with platform tools. Set `VOID_STATE_MACHINE_IR=1` to require the VSI machine path or `0` for the retained native assembly route; default auto falls back only on explicitly reported capacity. Enable `VOID_STATE_TRACE_BACKEND=1` to verify selection.
