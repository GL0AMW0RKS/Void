# ARM64 native state runtime ABI

`state_runtime.S` is position-independent AAPCS64 code, assembled with
Clang's ARM64 assembler. It uses no C implementation or operating-system
services. The C header specifies the callable ABI and is used by the test.
On macOS the public symbols have the conventional leading underscore; ELF
uses the bare symbol names. Define `VOID_A64_STATE_LOCAL` while
assembling an embedded runtime to omit public exports; the same runtime
can be linked into independently generated state objects.

## Layout (little endian)

A caller supplies an aligned 16-byte arena. `void_a64_state_size` computes its
size; `void_a64_state_init` initializes it after checking bounds and query
descriptors. Capacity is 1..131072; field count 1..16; query count 0..8;
group count 1..4096. This is a distinct ARM64 runtime arena, not a binary
serialization of the x86-64 internal layout.

| Offset | Representation |
| --- | --- |
| 0 | u32 capacity |
| 4 | u32 fields |
| 8 | u32 query count |
| 12 | u32 high-water mark |
| 16 | u64 column data offset |
| 24 | u32 live row count |
| 28 | optional cache control; bit 31 cache enabled, bit 30 virtual enabled, bit 29 group-epoch cache enabled, bit 28 packed index storage, bit 27 warm index active, bit 26 membership storage, bit 25 membership valid, bit 16 last-result valid, low 15 bits query/group |
| 32..191 | eight descriptors, 20 bytes each |
| 192 | one liveness byte per slot, padded to 16 bytes |
| column offset | field-major u32 arrays, stride capacity × 4 |
| end of columns | optional u32 cached answer |
| end of columns + 4 | optional u32 virtual field mask |
| end of columns + 8 | optional sixteen pairs of u32 affine base/slope |
| end of columns + 136 | optional u32 current mutation epoch |
| end of columns + 140 | optional 32768 (u32 epoch, u32 result) entries indexed by query × 4096 + group |
| end of columns + 262284 | optional 32768 packed u64 winner keys |
| end of columns + 524428 | optional eight u64 tuning counters |
| end of columns + 524492 | optional 4096 u32 group membership heads, slot+1 or zero |
| end of columns + 540876 | optional capacity u32 next links |
| end of columns + 540876 + 4×capacity | optional capacity u32 previous links |

The current size includes a 540876 + 8×capacity byte optional tail.
Old-sized arenas are accepted without caching or virtualization; 4 extra
bytes enable only the exact last-result cache, 136 also enable virtual
columns, and 262284 also enable the full per-query/group result cache.
524492 adds packed indexed winner maintenance. The complete allocation
enables adaptive membership lists when the program is eligible.

Put and update validate every relevant group and tie field before mutation.
Ascending slot order is used for dump; each uses wrapping u32 addition
with native four-lane NEON and a scalar tail. Fused drift (a consecutive
series of each updates without an intervening observer) computes
`dst+n*src` modulo 2^32; aliasing uses the equivalent `dst*2^n`.
The query scans live rows in
the requested group and reduces unsigned packed keys (inverted score for
max; lowest tie wins); no-row is UINT32_MAX. The last exact query/group result is cached in the optional tail word;
the full arena also caches every valid query/group result independently.
In the epoch-only tier, state-changing writes advance a global epoch
and clear last-result validity in O(1). The packed winner tier initially
uses the epoch fallback, then enables indexed maintenance after the first
query. Non-winning removals preserve a valid group winner. A newly
inserted better packed key updates it directly. Removing a winner
invalidates just that group's stamp; the next observation repairs it
exactly. Updates to fields unrelated to a query leave its group caches
untouched. Migration independently removes the old key and adds the new
key. Duplicate winners conservatively trigger exact repair. Boundaries,
wraparound, virtual and physical values use the same packed key.

For one query, at least two groups, a high-water mark of at least 128
and at least 32 live rows, a first cache miss builds a doubly-linked
membership list per group. Each live slot belongs to exactly one list.
Insertion, deletion and group migration maintain it in O(1); ranking-only
updates leave links unchanged. Repairs traverse only the requested
group. Multiple-query or small tables use the prior indexed plan, with
the independently guarded dense NEON path for physical, densely occupied
columns and scalar fallback for other shapes. No query-plan change alters
ordering or logical data.

Score-changing each/drift operations invalidate winner epochs globally;
a proven membership list stays valid because bulk updates cannot modify
group or tie fields. Other plans go cold until another observation.
Payload-only bulk updates preserve cached answers. Stream and scatter
use normal indexed row updates and retain prefix effects. Epoch zero is
reserved for uncomputed entries; on u32 rollover all 32768 stamps are
cleared before restarting at epoch one. Old-sized arenas retain their
corresponding lower-tier behavior. `void_a64_state_tune_stats` exposes
cache hits, uncached lookups, incremental improvements, dirty-only group
invalidations, preserved keys, global epoch invalidations, active mode
and membership repairs.
The opt-in `void_a64_state_virtualize` guard verifies that every live row
matches the proposed wrapping affine value (base + slope × slot), then
stores its coefficients and mask. The auto-discovery entry
`void_a64_state_try_virtualize` uses live slots 0 and 1 to infer base and
slope, then calls the same verifier. It returns success immediately for
an already virtual field without reading stale physical values; missing
origin rows or non-affine data cause optimization rejection, not a state
mutation. If both drift operands are virtual,
drift updates only coefficients; its physical column is left untouched.
A query reads virtual group/score/tie coefficients directly across live
rows without materialization, including after intermediate drift steps.
A guarded dense-table shortcut returns an endpoint in O(1) when all query
fields are virtual, group is constant, and score has no u32 wrap (or score
is constant and tie has no wrap). For wrapped affine values in at least
256 dense rows, the native modular helper binary-searches the minimum
normalized score using Euclidean floor sums. For fixed threshold t,
the difference of sums with offsets b+2^32-1-t and b counts exactly
the values above t. The tied indices solve a linear congruence modulo
2^32: remove the slope's power-of-two gcd, invert the remaining odd
number with Newton iteration, and reduce ties over the resulting arithmetic
progression using the same modular minimum algorithm. Max normalizes
score by complement first. Under the 131072-row bound, arithmetic fits
u64; each floor-sum call takes logarithmic reductions and the binary
search at most 32 steps. Sparse, irregular or unproven queries use the
exact membership/NEON/scalar reduction;
dump or a partial write materializes all virtual columns. A mixed
virtual/nonvirtual drift also materializes as a conservative fallback.
Deletion does not require materialization. Storage size remains unchanged
(the optimization reduces memory writes, not the arena reservation).
RNG preserves MT19937 output
order. Fold supports reduction-only triples. Scatter and stream retain
prefix effects and repeated-destination order. See `state_runtime.h` for
arguments, return codes, and callback contract.

## Verification and limits

```sh
bash compiler/tests/arm64/check_state_runtime.sh
```

The test runs on native ARM64 macOS/Linux or Linux cross-GCC + QEMU,
and skips only when neither route is available. It
compares 10,000 mixed randomized table operations against an independent
row reference, 4,000 RNG values across twist boundaries, and exercises
fold, scatter, stream, unsigned overflow and invalid input. It verifies
cache hits, alternating group/query cache reuse, all mutation paths,
forced epoch rollover, maximum group/query index and arena canaries,
with old-sized uncached/last-cache arenas for comparison, plus 10,000
randomized packed-index operations and 18,000 randomized min/max
membership operations. The tests walk every linked list after each
operation to verify live membership, forward/back links, and absence of
cycles or duplicates; fused drift is checked against repeated each including alias,
sparse rows, vector/tail lengths and wrapping extreme step counts.
Virtual tests verify guard rejection, unchanged physical data during
lazy coefficient drift, aliasing, mixed fallback, and materialization
on dumps and mutations, direct virtual reads across intermediate queries,
auto-inference rejection and repeated selection, and dense endpoint
shortcuts with sparse fallback. Modular extrema additionally compare
structured and 2,500 randomized score/tie affine sequences against
explicit row scans, including zero slope, ties, even/odd modular cycles,
negative slopes represented as u32, wrap and 131072 rows; a 1025-row
virtual table exercises 50 interleaved drift/query steps.

This includes adaptive packed-winner repair, single-query membership
indexing, guarded dense NEON reduction, NEON each, observer-free drift
fusion, checked automatic virtual inference, and a guarded dense affine
query shortcut. The native Void State frontend
selects fold, drift/virtual, stream and scatter only for proven source patterns.
It does not implement the full x86-64 per-chunk bitmap/tournament planner,
dynamic machine-code JIT tuning, or the general sparse/irregular coefficient
optimizer. The dense modular affine path is exact but deliberately scoped. Native Linux execution needs a Linux ARM64 test runner; a passed
macOS test alone does not prove it.


## Checked microbenchmark (optional)

```sh
bash compiler/tests/arm64/check_state_runtime.sh --benchmark
```

A native Apple Silicon run compared the epoch-only tier and the full
membership tier in alternating order. With 32768 rows, 64 groups and
2048 winner updates plus paired queries, all winners and checksums
matched. Median of three timed runs (excluding table construction):
75.840 ms epoch-only versus 1.664 ms membership, 45.58× on that workload.
Membership counters were 2112 repairs, 2048 dirty groups and 1984 cache
hits. This is an isolated runtime comparison, not an overall compiler
or application speedup, and it is not a CI performance threshold.
