# AArch64 Advanced SIMD backend

`neon.inc` provides NASM static instruction macros and validated x86-64
host-side dynamic instruction emission. For static encodings alone define
`VOID_A64_NEON_STATIC_ONLY` before including it. Otherwise include
`emitter.inc` first in host text.

The position-independent leaf reduction emitters take an existing emitter
context and append one entire function atomically, returning 0 or -1.
They use AAPCS64 x0 = pointer, x1 = unsigned element count and x0/w0 =
result. They read ordinary contiguous memory only, never read beyond count,
and use scalar handling for leftover elements:

| Function | Element | Result for zero elements |
| --- | --- | --- |
| a64_emit_neon_sum_u64 | u64 wrapping sum | 0 |
| a64_emit_neon_min_u32 | unsigned u32 minimum | UINT32_MAX |
| a64_emit_neon_max_u32 | unsigned u32 maximum | 0 |

Generate callable AArch64 objects (symbol `void_a64_neon_min_u32`,
underscore-prefixed on Mach-O):

```sh
bash scripts/compile_neon_reduction_arm64.sh min-u32 /tmp/min.o macho-object
bash scripts/compile_neon_reduction_arm64.sh max-u32 /tmp/max.o elf-object
```

This requires an x86-64 host for the NASM-emitted host code (Rosetta on
Apple Silicon). The generated kernels themselves are ARM64. The same
command accepts `raw`, `macho-asm` and `elf-asm`; objects are packaged
by the shared native ARM64 object writer.

`state_neon_dense.inc` is an AArch64 assembler macro for physical dense
table queries. It performs per-lane unsigned lexicographic score/tie
reduction and filters each lane by group. Sparse or virtual columns
and short tables remain on the scalar/virtual path. The macro preserves
score inversion and tie-breaking semantics without assuming single-group
input or touching caches.

Verification:

```sh
python3 compiler/tests/arm64/check_neon.py
python3 compiler/tests/arm64/check_neon_reductions.py
bash compiler/tests/arm64/check_dense_neon.sh
```

The first test compares static encodings with Clang when available.
The second exercises generated Mach-O objects natively on Apple Silicon
and, when Unicorn is present, packaged ELF images with emulated
Linux exit syscalls. Linux x86-64 hosts with cross-GCC and qemu-aarch64
also link and execute generated ELF objects. The third tests grouped
query keys against a scalar reference on native ARM64 or Linux QEMU.
CPU/ELF emulation is not proof of native Linux hardware execution.
No general automatic loop vectorizer is implied.
