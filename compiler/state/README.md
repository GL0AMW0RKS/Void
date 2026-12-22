# Void Native State Program (G5 / G8)

## Query Plan and Incremental Execution

`query front = min(priority) by pool[1] tie id` starts from a flat index by default. For a single-group query, if the program contains deletions or direct updates to the score field, the runtime can switch plans based on the actual modifications. When only one query is declared and there are 2 to 64 groups, the automatic plan can also repair per group. Other multi-group queries keep the flat index. You can append `plan flat` or `plan blocks` to the declaration to fix the choice. Multi-group declarations that use blocks are rejected.

- `flat` maintains the optimal key for each group and rescans on the next observation after the winner is removed.
- `blocks` reuses the space reserved for a single group for the optimal key of every 128 slots, a binary tournament tree, and a queue of blocks awaiting repair. After a winner is invalidated, the first observation merges all blocks awaiting repair and stops early when a parent node is unchanged. A bulk score write invalidates all active blocks. Repeated overwrites, deletions, empty blocks, and ties all follow the packed-key order.
- The collection is privately held by the current program. The returned tie, output order, final surviving rows, random number consumption order, and failure points are observable. When only writing columns other than the query key, the slot number and survival verification are retained, skipping index maintenance.
- For `batch n print(q(rand() % d))`, four-way queries are generated only when d is provably a power of two within the group range. The four answers on a clean index are read first, then output in order. Index invalidation, random-number block boundaries, and the tail fall back to element-by-element logic. This path is still single-threaded.

Run `python3 tools/emu/check_linux.py` to verify the three choices and recomputation model, cross-block operations, bulk fallback, and 81-group bounded-score combinations. The tests cover actually generated ELF code; a general equivalence proof remains to be implemented.

### Continuous Table Creation and Sequential Verification

[State frontend](native_parser.inc) records constants, loop indices, constant multiplications, and power-of-two remainders while parsing expressions. [Initialization code generation](native_init.inc) handles only the first top-level contiguous write loop of a single query. It requires a range from 0 to a positive integer constant N, N no greater than 131072, exactly one indexed write in the loop body, a tie key equal to the index or the index plus a fixed offset within a single group (the maximum strictly less than UINT32_MAX), an upper bound on group numbers less than the declared group count, and no prior insertions or bulk modifications. Shapes in which a field expression contains a query or random-number call, a fixed block plan, overwrite writes, nesting, or other unverifiable forms follow the original path.

Generated code writes directly into column arrays, preserving scalar arithmetic that may fail in the original order. Constant zero columns written for the first time utilize zero-initialized space. Live bits are filled at once, setting the number of rows, tie key offsets, and change counts. Ordinary fractions are still built row by row to form optimal keys. When the fraction equals the slot number and the grouping has a fixed period, the minimum only needs to access the first period, and the maximum only needs to access the last period.

Automatic scheduling can also establish the following order constraints from declarations and initializations.

- The initial score of a single group and the tie-breaking key are both equal to the slot number. When the minimum value at the front of the queue is changed to N or higher, move forward directly; when the maximum value at the front of the queue drops to 0, move backward directly. When modifying the end, changing other members, inserting, deleting, or batch editing scores, abandon shortcuts and use the original indexing rules.
- Multi-group minima support equidistant sequences with group number `i % G`. When the score is `(i * C) % N` or `(C * i) % N`, if N and G are powers of two, 2 ≤ G ≤ min(N,64), and C is odd, the compiler computes the modular inverse x and independently checks `(C*x) & (N-1) == 1`. Wraparound in u32 multiplication does not change the low bits. Group g's scores cover exactly all values whose remainder is `(g*C) % G`, so x can map the first and last scores back to slot numbers: the minimum step is `G*x`, and the maximum moves in the opposite direction, both modulo N. Building the table still writes N rows; finding the initial optimal key and step needs only O(G) computations.
- For at least 4096 rows, when the group number is known to be `i % G` and G is a power of two from 2 to 64, members can be visited with stride G even if the scores are completely unordered. Within a group, slots are blocked into 2048-slot chunks; on the first invalidation a digest for that group is built, and afterward only modified blocks are recomputed. The scan reads the current live bits, scores, and tie keys, allowing deletions, growth, and field updates. If insertion or migration makes the group number no longer match the slot number, mark the group as needing rebuild; at the next repair, discard the old digest and rebuild the bitmap from the live rows.
- The [runtime](native_group.inc) retains per-write checks. Cases such as a new key better than the last verified key, member migration, or traversal exhaustion invalidate the certificate. When repair is needed, the member bitmap is built again. Inputs that fail compile-time checks can still be validated at runtime.

Local variables become visible after the initializing expression has finished evaluating. The loop counter becomes visible after the lower bound is computed; the upper bound can read it. The compiler rejects `let x = x` and `for i in i..n` to avoid reading a stale slot value from a scope that has already ended.

The terminal `dump` keeps the buffer cursor and digit-table address across lines, reloading after each system write. For two adjacent columns that are initially both equal to the slot number, when the first column has never been modified and there are no subsequent insertions or related bulk updates, the current value of the second column is checked and the number conversion is reused only if they are equal. Output order, line breaks, and field counts remain consistent.

`python3 tools/emu/check_linux.py` compares against independent recomputation, the ordinary insertion path, and the actual ELF state area. Cases include non-integer periods, empty groups, minima and maxima, even multipliers, mismatched moduli, low-bit wraparound, head exhaustion, error exits, field differentiation, and multiple buffer flushes. The inverse check validates only this algebraic condition; overall transformation still relies on frontend analysis and tests.

### Full program retesting after virtual column inclusion

Run `bash scripts/bench_state_hand.sh` on macOS Rosetta, with 90 rounds per group, including process startup. The speedup is the lowest median time among the hand-tuned C++ implementations for each group divided by the Void median time. In the [full log](../../tools/state_bench/results/2026-12-13-virtual.txt), none of the seven groups reached 10×, and the script returned 1.

| Workload | Fastest C++ | Speedup |
|---|---|---:|
| Single queue | ordered | 0.992× |
| 64 queues | ordered | 1.050× |
| Permutation | inverse | 1.017× |
| Irregular | trees | 1.055× |
| Game world | hand-tuned | 1.154× |
| Phase switching | burst/tree | 1.025× |
| Tie-key variation | analytic | 1.034× |

In the game world, 89/90 rounds ahead; phase switching leads by 53/90 rounds; key changes in the same score lead by 62/90 rounds. Only the last group uses virtual columns, and 32 iterations all read coefficients from the first round. After removing the startup overhead, the win-loss reverses for this group, and it cannot be inferred from the full program data that the computation kernel is faster.

### Manual comparison within the same process

```sh
bash scripts/build_unix.sh
python3 tools/state_bench/bench_in_process.py --compare-tuning --rounds 150 --min-hand-speedup 10
```

[The measurement program](../../tools/state_bench/in_process.cpp) compiles [shapes.void](examples/shapes.void) into a [state object](../../docs/PLATFORMS.md#link-the-state-program-to-the-host) and runs it in rotation with four hand-tuned C++ implementations in the same x86-64 process. Each implementation first verifies both 956319-byte outputs in full, and an invalid descriptor is also tested. Timing includes initialization, queries, updates, formatting, and writing to the null device; Void allocates and releases the mapping each time, while the C++ implementations reuse static buffers. Timing excludes process startup, compilation, and verification. JIT search happens only when that path is actually chosen.

2026-12-13, macOS Rosetta single-threaded [raw results](../../tools/state_bench/results/2026-12-13-in-process.txt). The ratio is the reference time divided by the Void time.

| Implementation | Median ms | Ratio |
|---|---:|---:|
| Void default | 0.263375 | 1.000× |
| C++ packed keys | 9.230875 | 35.048× |
| C++ two-pass vector scan | 2.545833 | 9.666× |
| C++ known exception position | 1.378292 | 5.233× |
| C++ mathematical formula | 0.236604 | 0.898× |
| jit, arithmetic progression disabled | 1.745542 | 6.628× |
| plain, shifted initialization disabled | 0.578958 | 2.198× |
| eager, delayed write-back disabled | 0.439312 | 1.668× |
| delayed, virtual columns disabled | 0.318626 | 1.210× |
| exceptions, tie-key exception encoding enabled | 0.249000 | 0.945× |

The final acceptance only compares the default Void with the fastest C++. Void is ahead of 34/150 rounds, with a median per-round speedup of 0.917×, and did not pass the 10× threshold. This experiment only covers a single fixed load. Each optimization has prerequisites, and turning off a previous step may also disable subsequent optimizations.

#### Seven-group whole program comparison (2026-12-13, after adding coefficient multiplexing)

Run `bash scripts/bench_state_hand.sh`. The [full log](../../tools/state_bench/results/2026-12-13-seven.txt) retains every hand-tuned candidate and all failed thresholds. On Apple Silicon, x86-64 runs under Rosetta, single-threaded, with C++17 `-O3`. Each implementation is launched 90 times in rotation, including process startup, table construction, computation, search, and output to the null device. The table reports median process time; the multiplier is the fastest hand-tuned median for the same group divided by the Void median.

| Input | Void ms | Fastest hand-tuned C++ ms | Multiplier |
|---|---:|---:|---:|
| Single queue | 6.674 | 6.862 | 1.028× |
| 64 queues, ordered | 7.246 | 7.574 | 1.045× |
| 64 queues, permuted | 7.891 | 7.961 | 1.009× |
| 64 queues, irregular ties | 8.172 | 8.390 | 1.027× |
| Game world | 8.232 | 9.500 | 1.154× |
| Staged | 7.171 | 7.248 | 1.011× |
| Tie-key variation | 7.181 | 7.083 | 0.986× |

The game world leads in 82/90 rounds, staged in 52/90, and tie-key variation in 43/90. The seventh group measures 1.005× in the [independent retest](../../tools/state_bench/results/2026-12-13-reuse.txt), leading in only 44/90 rounds. The win-loss direction differs between the two runs, so a small median difference cannot support a claim of consistently beating the hand-tuned version. All seven 10× thresholds were missed.

In this historical measurement, the mathematical-formula C++ reference for the seventh group uses the known input directly. Void verifies the two columns at execution time and then reuses them 31 times. With coefficient reuse disabled the time is 7.553 ms; with the arithmetic progression path disabled, 8.824 ms; and with JIT also disabled, 16.369 ms. An independent diagnostic with the arithmetic progression path disabled records 31 shape switches, 16 search rounds, and 362 update-and-reduction merges. These counts describe the fallback path. The [full log before coefficient reuse was added](../../tools/state_bench/results/2026-12-13-drift.txt) is also retained.

Run `python3 tools/state_bench/profile_shapes.py --rounds 90` to diagnose the seventh group separately. The medians for the four programs are: state declarations and query definitions only, 5.447 ms; plus initialization, 5.406 ms; executing all queries, 5.693 ms; and including the full 956319-byte output, 5.790 ms. Even the shortest program has significant startup cost. Independent-process noise and code-generation differences mean these values cannot be subtracted directly; diagnostics do not enter performance acceptance.

#### Full procedure manual adjustment comparison

Run `bash scripts/bench_state_hand.sh`. By default each input gets 90 rounds with a minimum multiplier of 10. If any group misses the threshold or fails output verification, the script ultimately returns non-zero. `ROUNDS` and `MIN_HAND_SPEEDUP` adjust the experiment parameters. For queue cases, `--hand-only` times only automatic Void and all applicable hand-tuned references. Removing that option additionally compares versions with table construction, order propagation, interval grouping, and output optimization disabled.

The following is historical data from before the bulk-write comparison was added. For the latest results, see [Batch Random Write and Chunked Reconstruction](#batch-random-write-and-chunked-reconstruction). The machine is Apple Silicon, and both sides are Rosetta x86-64 single-threaded processes. C++17 uses `-O3`. Before timing, all answers and final fields are verified, launch order is rotated, and timing includes startup, table construction, runtime search, and full decimal output to the null device. Each group uses the fastest hand-tuned median measured in this run. Single queue also gained a head-of-queue counter exploiting monotone updates. For staged inputs, all nine combinations are calibrated first, then the best fixed plan and the best switching plan are compared formally.

| Input | Void median ms | Hand-tuned C++ median ms | Hand-tuned / Void |
|---|---:|---:|---:|
| Single queue | 4.292 | 4.399 | 1.025× |
| 64 queues, ordered | 4.435 | 4.523 | 1.020× |
| 64 queues, permuted | 4.837 | 4.770 | 0.986× |
| 64 queues, irregular ties | 4.973 | 5.152 | 1.036× |
| Game world | 6.973 | 7.727 | 1.108× |
| Staged | 5.387 | 5.225 | 0.970× |

Run the 90 round independently again using the unified script. According to the order in the above table, the multipliers are 1.039×, 1.019×, 0.983×, 1.047×, 1.098×, 0.955×. The outcomes of the two runs are consistent. Results close to 1 are prone to being affected by system load and process startup, and cannot be used to infer that other workloads will also be ahead.

The independent diagnosis of irregular isomer inputs shows that the automatic version uses known group intervals, without the need to initiate a bitmap kernel search. The diagnostic version with interval optimization turned off completes the 6 round of machine code search, executing generated code 4919 times in 5943 ordinary dispatches. The timing process and diagnostic process are independent of each other. The game world does not meet the conditions for consecutive table building and still follows the original path, 90 aligning with Void quickly, 86 directed. None of the six inputs reached 10×.

### Batch Random Write and Chunked Reconstruction

[The compiler](native_scatter.inc) recognizes counting loops whose body contains only `t[rand() % P].field = rand() % Q`. The index may be bound by a local `let` in the same loop, and the right-hand side may omit the remainder. The modulus must be a power of two representable by a mask. Only ordinary data columns or score columns exclusively owned by a single group and single query are supported. Outer variable assignments, extra observations, use of the loop counter, and similar cases keep the original loop.

[The native runtime](native_scatter_runtime.inc) checks that all allocated slots are live and that the maximum index is less than the slot upper bound N. For score columns it additionally requires at least ⌊N/2⌋ iterations and an index mask of at least ⌊N/4⌋. When the conditions hold, the score index and order certificate are invalidated only once. Each round unrolls four pairs of reads, preserving write order and allowing indices to collide. Random numbers are consumed as usual even when the modulus is 1. When crossing the buffer boundary of 624 random numbers, pairs are processed one at a time. If the guard fails, writes are checked individually, preserving the exit behavior on encountering an invalid slot.

When the automatic plan has accumulated at least eight local repairs since the last block rebuild, the query after the next full-table invalidation rebuilds the block digests directly. Rebuilding resets the count; if there are not enough subsequent local repairs, it falls back to a flat scan. This threshold is a heuristic choice. The [Linux simulation](../../tools/emu/check_linux.py) checks that all eight batches hit the path and verifies the fallback after additional contiguous dense writes. There is also an [independent output case](../tests/e2e/74_scatter.void).

Run `python3 tools/state_bench/bench_phases.py --compare-tuning --rounds 90 --min-hand-speedup 10`. Formal timing covers nine phase combinations and two newly added hand-tuned implementations. The latter two consume the random-number buffer directly during dense phases and write sequentially, building the tree or block digests once before the first query. Preselection is used only to report plan predictions; the threshold takes the minimum of the eleven hand-tuned medians divided by the automatic Void median. Wins are counted separately per round, and processes within a round execute in rotated order.

Terminal output inlines the conversion of two three-digit decimal groups for integers from 1000 to 999999. Larger values are first split at one million, with the high part between 1 and 4294. Conditional moves select the high-part length, avoiding a data branch at one billion. Columns known to be less than 1000 keep the original specialized path. At compile time, `VOID_DISABLE_LONG_DUMP` disables inlining for seven- to ten-digit numbers. An [assembly-time assertion](native_layout.inc) checks that multiplication and shifting yield the same quotient as division by 1000 for all u32 values. Only the quotient formula is verified; write order and buffer boundaries remain covered by tests. The compiler switch `VOID_DISABLE_MEDIUM_DUMP` can disable inlining. Running each 90 times alternately on the same host reduced the permuted queue from 6.378 ms to 6.195 ms, and all six standard outputs were byte-identical.

#### 2026-12-13 Full program retest

Rosetta x86-64 single-threaded processes on Apple Silicon, with hand-tuned C++17 using `-O3`. Run `bash scripts/bench_state_hand.sh`, including startup, computation, search, and all output. Each group and version runs 90 times in rotation. Times in the table are the medians from the first round; a larger multiplier means Void is faster.

| Input | Void ms | Fastest hand-tuned C++ ms | Hand-tuned / Void |
|---|---:|---:|---:|
| Single queue | 5.110 | 5.174 | 1.013× |
| 64 queues, ordered | 4.475 | 4.575 | 1.022× |
| 64 queues, permuted | 4.502 | 4.601 | 1.022× |
| 64 queues, irregular ties | 7.052 | 7.251 | 1.028× |
| Game world | 7.270 | 8.068 | 1.110× |
| Staged | 5.052 | 5.178 | 1.025× |

The game world leads in 86/90 rounds. Staged beats hand-tuned `burst/tree` in 56/90 rounds. Disabling bulk writes, repair history, and runtime machine-code search one at a time on the same staged program yields times of 6.328, 5.100, and 5.868 ms, respectively. The three gains cannot be multiplied. The diagnostic version records 8 bulk writes, 4 search rounds, and 2064 uses of generated machine code. The diagnostic process is not timed.

The [first-round record](../../tools/state_bench/results/2026-12-13-a.txt) and [second-round record](../../tools/state_bench/results/2026-12-13-b.txt) both retain all failed thresholds. The second round ran 90 times each, giving 1.009×, 1.033×, 1.027×, 1.088×, 1.092×, and 1.020× in table order. The game world led in 83/90 rounds. Staged led in only 46/90 rounds, with a median per-round multiplier of 1.001×, which does not support a claim of a stable advantage. Between the two rounds the scope of uninitialized variables was fixed; the six Mach-O programs were byte-identical. Neither test batch reached 10×, and neither covers native ARM64 or multi-threaded performance.

### Runtime Switching and Stage Experiment

In a single-group plan, each candidate query independently records key changes since the last fix, and the upper limit N for slots is set to the maximum allocated slot number plus one. When a stale answer is read, if N ≥ 512 and the change count does not exceed N/16, the flat plan will rebuild all active blocks at once and enable blocking. The blocking plan stops maintaining the queue when cumulative changes reach N/2, retaining the independent global optimal keys. On the next promotion, all blocks are reconstructed to avoid reading an outdated tree. Bulk partitioning invalidates the whole table, and the automatic plan decides whether to retain blocks based on recent block fix counts during observation. The threshold is chosen heuristically and is not trained according to hardware. The count targets key operations, and overwritten rows are deleted before being inserted. In a single-group, single-query scenario where only partitioning changes are made, only one update is processed; precise counting can stop after exceeding the promotion threshold.

[The fixed input](examples/phases.void) initializes 16384 tasks and repeats for eight rounds. Each round first changes scores at random 65536 times and queries once, then performs 256 consecutive fetches of the queue head, score changes, and queries. Finally all rows are output. The runtime has no phase identifier and does not choose strategies based on the input file name. The Linux ELF simulation reads counters in the state area, obtaining 1 promotion and 0 fallbacks. The previous version had 8 promotions and 7 fallbacks. Explicit fixed plans have zero switches. The tests also cover deletion, reinsertion, nested queries, bulk changes, slot errors, and invalid-queue rebuilds.

[The reference](../../tools/state_bench/phases.cpp) uses a hand-written bulk MT19937, packed keys, and identical decimal output. During calibration it uses scanning, a row-by-row tournament tree, and a lazily repaired block index in the two phases respectively, measuring all nine combinations for nine rounds each. The fixed plan picks the fastest on the diagonal, while the per-phase plan may use any combination and knows the phase boundaries in advance. Independent timing includes process startup, initialization, switching, rebuilding, computation, and final output to the null device. All combinations are first checked against the same SHA-256, `9933ec704de4025ae95a53d9850161ce660be331908070f3eab7a36c3edf1aaf`. Calibration and formal timing reuse the same input, so the results do not show generalization performance on unknown distributions.

The following is historical data from before the bulk-write reference was added. Apple Silicon, Rosetta, x86-64, single-threaded, C++17 `-O3`. A separately compiled diagnostic version records the median cumulative time of each phase over eight rounds, excluding cold start, initialization, and the final dump. Each phase already includes the digit conversion of its output rows.

| Fixed C++ scheme | Dense writes ms | Frequent queries ms |
|---|---:|---:|
| Scan | 0.619 | 22.984 |
| Row-by-row tree | 5.783 | 0.062 |
| Lazy blocks | 0.711 | 0.222 |

Formal measurements do not insert phase timing, the rotation sequence has a total of 40 cycles.

| Scheme | Whole-process median ms | This time / Automatic Void time |
|---|---:|---:|
| C++ fixed blocks | 5.117 | 0.932× |
| C++ scan then switch to row-by-row tree | 4.907 | 0.894× |
| Automatic Void | 5.488 | 1.000× |
| Void fixed blocks | 6.069 | 1.106× |
| Void fixed flat | 23.944 | 4.363× |

The advantages of staged approaches vary with the read-write ratio, and fixed partitioning is close to the better scheme in both stages. Automatic switching improved the total program time of Void itself, **but did not pass the 10× threshold of relatively fixed manually-tuned C++**. The measurements only involved this set of workloads and three candidate structures. Early C++ using the standard library random number generator was slower, and the final comparison used a version where both sides generated in batches.

```sh
bash scripts/build_unix.sh
python3 tools/emu/check_linux.py
python3 tools/state_bench/bench_phases.py --rounds 40 --min-fixed-speedup 10
```

The last command returns non-zero if it misses the threshold; omitting `--min-fixed-speedup 10` measures only.

### Incremental repair of multiple queries

[The native implementation](native_group.inc) appends 34616 bytes of metadata and a 16 KiB membership bitmap per group only for programs with a single query, 2 to 64 groups, and no specified plan. Bitmaps are written on demand. If no ordered state was established at compile time, then once the slot upper bound reaches 512, the first read of a result invalidated by row-wise modifications first verifies whether the queue head can be advanced directly.

1. When all slots are alive and the group number equals the slot number modulo the number of groups, check the complete sort key for each group (the score adjusted for direction and the tie-breaking key). Traverse in increasing slot number order, allowing one rotation. If there is one descent, the minimum key of the previous segment must be greater than or equal to the maximum key of the subsequent segment. At runtime, only the ordered segments are consumed.
2. If the above verification fails and the number of rows N and the number of groups G are both powers of 2, try a cyclic step size. For each group, find the slots of the smallest and second smallest keys, and take the difference modulo N as the step size d. The slots within the same group ensure that G divides d, then check that d/G is odd, i.e., gcd(d, N) = G. This way, starting from the smallest key, it exactly visits all N/G slots of the group. Check keys one by one to ensure they do not decrease; only if all groups pass is it enabled. N's mask reuses the starting point field of the bitmap scan, and the loop plan is cleared before reverting to the bitmap.
3. Advance one step when removing the head of the queue. Reinserted keys cannot be smaller than the last verified key. Ordinary equidistant plans also require that the insertion slot be before the current head of the queue. Other deletions, low-key insertions, or exhaustion of the head will deactivate this set of shortcuts. When a fix is needed, rebuild the bitmap according to the currently alive rows. Bulk rescoring clears the ordered state and rescans.
4. When both types of verification fail, perform a plane recalculation first. The second time, read line by line for failure and then install the bitmap. The following thresholds apply only to the bitmap path.

- The 64 bitmap scan begins testing three-segment handwritten generated machine code on Unix, comparing methods to clear the least significant bit, conditional moves, and delayed reads of the same-key, continuing the sampling, verification, and rollback mechanisms from the previous section.
- After a total of 128 group repairs, check the member slot spacing and complete sort key during the first repair of each group. One decrease is allowed, and the minimum key of the front segment must be greater than or equal to the maximum key of the back segment. Only the ordered back segment is consumed after verification passes. Move forward according to the slot spacing when removing the head of the queue. New members must be placed before the head of the queue and have keys no smaller than the maximum key of the back segment. Other deletions, disorderly insertions, or exhaustion of the back segment will all deactivate this shortcut.
- When the head of the queue cannot be advanced directly, the program with an upper slot limit of 4096 can cache the optimal key for each slot in each group, every 2048 slots. After the first creation, only modified blocks are recalculated. For smaller tables or when the repair threshold has not been reached, the bitmap of the group is traversed.

[The 64-queue input](examples/pools.void) has 65536 rows and updates the head of the queue in each group in turn, 4096 times in total. There is also a [permuted input](examples/permuted.void) and an [irregular-tie input](examples/irregular.void), which only modify the initial scores. Before timing, Python verifies each program's 4096 answers and 196608 final fields by repeatedly scanning all groups. Timing rotates launch order and includes process startup, table construction, search, and full output. Hand-tuned C++ references include a per-group tournament tree and a head-of-queue counter that exploits the known monotone update pattern. The permuted input has an additional hand-tuned version that advances by a known modular inverse. The irregular-tie input uses only the tournament tree. Each input is accepted against the fastest available hand-tuned version.

```sh
bash scripts/build_unix.sh
bash scripts/check_unix.sh
python3 tools/emu/check_linux.py
python3 tools/state_bench/bench_pools.py --rounds 24 --min-hand-speedup 10
python3 tools/state_bench/bench_pools.py --rounds 24 --min-hand-speedup 10 --permuted
python3 tools/state_bench/bench_pools.py --rounds 24 --min-hand-speedup 10 --irregular
```

The following is historical data before adding continuous table creation optimization. On Apple Silicon, the median of single-thread measurements of Rosetta x86-64 is taken. The multiplier equals the time when manually called divided by the time when using Void.

| Input | Rounds | Automatic Void ms | Hand-tuned C++ ms | Multiplier |
|---|---:|---:|---:|---:|
| Game world | 40 | 8.329 | 9.164 | 1.100× |
| Single queue | 40 | 5.062 | 4.583 | 0.905× |
| Staged, fixed blocks | 40 | 5.484 | 5.355 | 0.976× |
| Staged, scan switching to tree | 40 | 5.484 | 5.160 | 0.941× |
| 64 queues, ordered, tournament tree | 24 | 4.872 | 5.084 | 1.043× |
| 64 queues, ordered, head-of-queue counter | 24 | 4.872 | 4.531 | 0.930× |
| 64 queues, permuted, tournament tree | 24 | 5.061 | 5.147 | 1.017× |
| 64 queues, permuted, modular inverse | 24 | 5.061 | 4.678 | 0.924× |
| 64 queues, irregular ties, tournament tree | 24 | 6.364 | 5.290 | 0.831× |

The same-run rotated delayed-verification build (`VOID_DISABLE_DENSE_ORDER`) takes 6.015 and 6.333 ms on the ordered and permuted inputs, respectively. Early verification yields 1.235× and 1.251×, respectively. Disabling only the cyclic stride gives 6.389 ms on the permuted input. Independent diagnostics confirm that neither regular input starts JIT or scans the bitmap. Even with the same execution path, a separately built JIT-disabled version still shows timing variation, so this difference cannot be attributed to generated code.

Irregular isomer input completed 6 round searches, 5943 ordinary dispatches, 1024 uses of generated code, and the last time selecting the static version. The median with JIT disabled is 7.726 ms. The above counts are from an independent diagnostic process; the selection of the timing process may differ. All three 64 queue commands did not reach 10×, exit code 1. Removing the threshold allows retesting individually.

### Find the extrema of the wrapping arithmetic sequence

[The frontend](native_parser.inc) matches the complete counting loop `for k in start..end { each items.score += delta print(best(0)) }` in the automatic plan. It is limited to a single query, a single group, constant group number 0, and a loop variable that is not observable in the loop body. The original range checks still run, preserving the semantics of non-zero start, empty range, and reverse range. Extra statements, expression operations, or fixed plans keep the original loop.

[The native execution code](native_drift.inc) checks for at least 4 iterations, at least 2048 rows, all slots live, and different source and target. It reads all rows of both columns and verifies that the current score is `a*i+b` and the increment is `c*i+d`, both wrapping as u32. If verification fails, it performs the original update, indexed query, and output. If verification passes, each step changes the coefficients to `a+c` and `b+d`, and only at the end of the loop writes the whole column back and invalidates the index. Between two prints, the program can observe only the winner's tie key.

If the compiler confirms that all whole-column updates belong to such loops and that no single-row field assignment writes to the score or either increment column, the runtime may also retain both sets of coefficients after the loop ends. The cache key includes the increment columns and row count. Insertions, whole-row replacements, or falling back to an ordinary loop all clear the cache. Deleting rows breaks the whole-table liveness check. Changing only the tie key allows reuse, because ties still read the current tie key. Switching the increment column triggers re-verification. `VOID_DISABLE_DRIFT_CACHE` disables reuse alone, while `VOID_DISABLE_DRIFT` disables the entire arithmetic progression optimization.

[Representation selection](native_virtual.inc) runs after all reads and writes have been parsed. If there is exactly one contiguous table construction, no deletions, all queries are in recognized bulk loops, and a single unchanged independent increment column is used, intermediate write-back can be deferred until final output. If there are also at least 2048 rows, both columns initially are constants or linear expressions of the index, and the increment does not overlap the key, the compiler emits coefficient descriptors directly, skipping initialization and write-back of both columns. The first loop can use coefficients even if it has only one step. Final output computes both values per row, preserving slot order and u32 wraparound. Other programs can still go through runtime verification. Adding an ordinary query, modifying scores, or changing the increment all prevent this representation choice.

`VOID_DISABLE_SHIFTED_INIT`, `VOID_DISABLE_DELAYED_DRIFT`, and `VOID_DISABLE_VIRTUAL_COLUMNS` disable shifted tie-key initialization, delayed write-back, and direct coefficient generation, respectively. The optional `VOID_EXPERIMENT_VIRTUAL_TIE` stores exceptions as the XOR of the actual value with the default tie key. The two measurements had different directions, so it is off by default.

To find the minimum, let the modulus m initially be 2 to the 32nd power and the slot range be [0,n). If a is greater than m/2, reverse the finite sequence, change the start to the last value, and change the stride to m-a. The first term is minimal in each segment that does not wrap. Apart from the first segment, the first term at the j-th crossing of a modulus is `(b-j*m) mod a`, where j runs from 1 to `floor((a*(n-1)+b)/m)`. The next round only needs to continue finding the minimum among these first terms, and the new modulus a is at most half the previous one. The score maximum is converted to the same problem by bitwise complement.

After finding the optimal value, solve the linear congruence using the original coefficients. First, cancel out the common factors of 2, find the modular inverse of the odd part, and traverse according to the solution's period while comparing the actual equivalent keys. Constant fractions may need to check all equivalent keys. Verification and final writing back is still linear work, and logarithmic complexity cannot be claimed for the entire program.

### Data Form Switching and Update Merging

[The independent input](examples/shapes.void) has 32768 rows. Each row contains a group number, tie key, score, and increment. Each whole-table update uses u32 wraparound addition and outputs the tie key of the minimum score. Every 12 updates, the tie key of slot 1023 switches between 1036 and 1. There are 384 queries in total, and finally all fields are output. The full standard-output SHA-256 is `c4fa9ef43479f32269eff0ccf17083e94784b5b3d0f9ab23fe5200267bd275d9`.

- When the tie key satisfies `id = slot + bias` without wraparound, the first slot with the extreme score is the winner. The other candidate group allows any valid tie key. Both groups are generated on the same page and retain their own pointer, sample count, cost, winner, and remaining budget. Switching uses a writable state area; once the code page is sealed as RX it is no longer rewritten.
- For any tie key, the vector candidate first finds the extreme value, and then every 16 scores form a hit mask, reading only the tie keys in the hit slots. Insertions and deletions simultaneously maintain the number of slots not meeting the offset and the XOR value of these slot numbers. When the number is 1, the XOR value gives a unique exception slot. If the offset does not wrap around and the exception is outside the scan range or its score is not equal to the extreme value, the search can end at the first hit. Otherwise, a complete comparison of all hit tie keys is performed.
- The flat index can hand adjacent complete blocks to the same code segment, with the range limited by the current sampling budget. Partial blocks or blocks with holes keep per-block checking. In the single-group, single-query case, if vector code is currently selected, the whole table is live, the row count is a positive integer multiple of 128, and the budget suffices, `each` computes the extremum while updating scores, then calls the selected kernel's tie-key handling segment. The data shape is checked before each write. Block plans, insufficient budget, untrained shapes, and similar cases use ordinary updates and mark invalidation.
- The [simulation regression](../../tools/emu/check_linux.py) changes shape at every block, verifies that both groups complete 12 samples each independently, and checks output when memory mapping or execute permission is disabled. The [real-hardware script](../../tools/state_bench/bench_shapes.py) additionally uses a version that fixes the vector candidate only during testing, compares it with versions that disable JIT and vector updates, and checks minima, maxima, duplicate ties, source and target in the same column, overflow, exception-slot migration, holes, and the tail. Diagnostics and the fixed-candidate version do not enter the main results.

After running `bash scripts/build_unix.sh`, execute `python3 tools/state_bench/bench_shapes.py --compare-tuning --rounds 90 --min-hand-speedup 10`. The [hand-tuned references](../../tools/state_bench/shapes.cpp) include a single-pass merged update with packed-key comparison, a two-pass vectorized extremum and tie-key search, and an SSE4.1 version that knows the unique exception position and value in advance. The SSE4.1 reference falls back to the packed-key implementation on CPUs that lack the relevant instructions. A fourth hand-tuned reference derives each round's wrapped arithmetic progression directly from the input formula, with no runtime verification of the two columns. On this input the automatic version hits 32 arithmetic progression loops and reuses coefficients 31 times. The script separately defines `VOID_DISABLE_DRIFT` to verify the fallback JIT path. When comparing sub-options of that path, use `Void without drift` as the baseline. The unified script compares each of the seven inputs with its own fastest hand-tuned reference.

### Native runtime machine code search

Single-group scans for a single query and multi-group bitmap scans enable the [native generator](native_tune.inc) by default in macOS and Linux x86-64 standalone programs. The index strategy and the scan-code choice are independent. `plan flat` and `plan blocks` fix only the index strategy. Multiple queries or Windows PE use static scanning.

- When running a single group, only complete 128 row blocks are allowed to enter the search. If there are gaps in the entire table, use SSE2 to check the live bytes of the current block. When there are gaps at the end or within the block, use the original scalar implementation. The 64-th qualifying scan triggers generation. The first record gives the difference between the tie and the slot number; subsequent insertions, replacements, and deletions maintain the number of rows that do not meet this difference value. Only when the difference is consistent and does not wrap around, after calculating the optimal score, can the slot number of the first hit plus the offset be directly used. When the condition fails, switch to a candidate group that compares complete keys, and upon recovery, the original specialized code and collected samples can be reused.
- Each process requests a page of 4096 bytes of private writable memory. A single-group scan emits two groups of three segments x86-64, while multi-group bitmap scans still produce one group of three segments. The generator binds column offsets, min/max direction, and observed tie offsets. The generic version compares 64 bit-packed keys. The version with arithmetic tie only needs to compare scores; when supporting SSE4.1, the third candidate uses a four-way vector reduction and then finds the first matching position. After generation, it switches to read-only executable permission. If allocation or permission switches fail, this search is disabled and the static path is used. The program only keeps machine code within the process, and it is reclaimed by the system upon exit.
- Each round uses 12 consecutive real blocks to alternately test the original implementation and the three candidates on the same read-only input. The cost is recorded with LFENCE and RDTSC, and then the complete 64-bit key is compared. If any candidate does not match during sampling, the search is stopped and the original implementation’s answer is returned. The budget for each group is reduced according to the actual number of blocks processed, typically reselecting every 1024 blocks. When at least 8192 rows and planar indices consecutively select the vector version twice, the next budget is 8192 blocks. Multi-group bitmaps are still reselected based on 1024 ordinary dispatches. Reselection only switches pointers, without rewriting executable pages. Sample checking does not constitute formal equivalence proof.
- If the state loop does not read or write its own index, and all reachable helper functions retain r9, the compiler will put the remaining count in r9d. There are regression test cases for empty intervals, reverse intervals, index rewriting within loops, and nested calls.

The retest commands are as follows. The last one will be compiled separately into two versions with search and diagnostics disabled. The diagnostic mode outputs binary counts through standard error, and official timing does not include this diagnostic. The build with search disabled retains the same indexing strategy, runtime shape statistics, and compiler optimizations, only prohibiting the generation of dynamically dispatched code. Ordinary programs do not output counts.

```sh
bash scripts/build_unix.sh
bash scripts/check_unix.sh
python3 tools/emu/check_linux.py
python3 tools/state_bench/bench_phases.py --compare-tuning --rounds 56 --min-hand-speedup 10
```

The historical single-group version measurement uses Apple Silicon, Rosetta, x86-64 single-thread and the aforementioned frozen input. The independent diagnostic run completes 4 rounds of search, ultimately selecting vector candidates, with 3977 non-sampling calls executed to generate code, and 0 candidate rejections. Formal timing uses the same output checksum and process timing method. Fixed C++ and forced switch C++ are timed separately after nine-group calibration.

| Scheme | Median ms | Same index, search off ms | Off time / On time |
|---|---:|---:|---:|
| Automatic Void | 6.518 | 6.752 | 1.036× |
| Void flat | 14.235 | 27.141 | 1.907× |
| Void blocks | 8.092 | 7.585 | 0.937× |
| Hand-tuned C++ fixed blocks | 6.275 | — | — |
| Hand-tuned C++ scan then switch to row-by-row tree | 6.065 | — | — |

Void automatically achieved **0.963× and 0.931×** on the two manually adjusted versions, with a 10× threshold returning 1. Enabling search does not provide stable gains, the block plan scans fewer times, and the costs of process startup, generation, and timing still need to be accounted for. Previous comparison rounds with the same automatic indexing recorded 0.965× and 1.148×, so it is not appropriate to interpret a difference of a few percent as a definitive improvement. Additional tests on the original queue and game, each with 40 pairs, yielded 0.923× (4.620 / 5.008 ms) and 1.096× (8.402 / 7.665 ms) respectively. At that time, the game used multiple query sets and had not yet integrated the generator.

### Double-load retest

Apple Silicon runs x86-64 via Rosetta, single-threaded, 100 pairs per test, alternating sequence, full output verification. The game retains the original frozen input. The new queue stress test is designed by this project, with 65,536 records, 4,096 times of fetching the first item and lowering its priority, finally outputting the complete state. Manually tuned C++ uses a bottom-up constructed tournament tree. The multipliers in the table are the median time of the manual tuning divided by the median time in Void.

| Workload | Hand-tuned C++ ms | Void ms | Multiplier | Pairs won by Void |
|---|---:|---:|---:|---:|
| world | 7.700 | 6.993 | 1.101× | 98 |
| queue | 4.687 | 5.585 | 0.839× | 4 |

The following two measurement commands each executed 10× acceptance, both of which returned failures this time. The Linux simulation has checked the complete output of both ELF files. On Windows, only the compiler and PE were rebuilt this time; performance was not re-tested on the Windows host.

```sh
scripts/build_unix.sh
clang++ -arch x86_64 -std=c++17 -O3 tools/state_bench/native_reference.cpp -o build/native/reference
clang++ -arch x86_64 -std=c++17 -O3 tools/state_bench/queue.cpp -o build/native/queue-ref
python3 tools/state_bench/bench_win64.py build/native/voidc-macos build/native/reference --target macos --hand-only --rounds 100 --min-hand-speedup 10
python3 tools/state_bench/bench_win64.py build/native/voidc-macos build/native/queue-ref --target macos --workload queue --rounds 100 --min-hand-speedup 10
```

### Waste Analyzer

`python3 tools/emu/waste.py tools/state_bench/queue_profile.cpp --bound 256` uses clang++ -O3 to generate an ELF object for a standalone computation function; the project loader and Unicorn record instructions and read accesses. The entry point is `extern "C" long entry()`, and scale can be passed through `volatile long g_bound`. Only relocations implemented by the loader and computation functions with no external dependencies are supported. `--budget` limits the instruction count, and `completed` in the result indicates whether execution finished.

The read model is 32 KiB fully associative LRU, 64 byte-line. unused_line_bytes counts the bytes not read during residency. repeated_integer_ops counts the partial register arithmetic instructions at the same address and same input among the most recent 65,536 different signatures. adjacent_load_candidates marks adjacent, cross-line MOV loads without direct register dependencies. These metrics are used to locate candidates, while the actual hardware wait, time savings, and semantic equivalence need to be verified independently.

## Native entry

`build/native/voidc.exe` is a hand-written x86-64 assembly compiler. The build seed uses only NASM; after that, voidc handles .void to PE directly. The compiler and state programs import only kernel32. Windows x64 example:

```bat
build\native\voidc.exe compiler\state\examples\world.void build\native\world.exe
build\native\world.exe > world.txt
```

Rebuild the compiler from the root directory of the warehouse (first create the build/native directory):

```sh
nasm -w-pp-macro-redef-multi -f bin compiler/native_seed.asm -o build/native/voidc.exe
```

The native frontend reuses the Void lexer and emits the x64 instruction. Column storage, grouped indexing, update invalidation, MT19937, delayed movement, and decimal buffer output are all implemented in assembly within the repository. During compilation, specialized code for full-row writes and final output is generated based on the field layout. The PE loader zeroes the state area, and the same binary uses a fixed virtual address. Currently, each program has 1 sets, up to 16 fields, 8 queries, and 131072 slots; the upper bound for each declared group is 4095. Native batches publish results sequentially; the following dual-threaded data from old experiments belongs to the C++ emission path.

### Native comparison

x86-64 executes under Rosetta on Apple Silicon, with a local test host for Void that adapts only to kernel32. Both C++ references are compiled to x86-64 with clang -O3. The workload is the fixed world.void; all 707680 outputs are verified, with SHA-256 `72cdc4024b884a41e8a576042704366ddafacca1a3b750fef1f5367e5f366ecb` (LF). Timing includes process startup, all computation, decimal formatting, and writing to the null device, over nine rounds in rotated order. The medians are 262.756 ms for the ordinary scan, 9.901 ms for the hand-tuned index with delayed movement, and 11.647 ms for Void. Native Windows x64 on real hardware remains to be measured. The old experiments omitted text output, so they cannot be compared across tables.

In the developer command line retest on Windows x64 (C++ compiler and Python used only for measurement):

```bat
cl /nologo /O2 /std:c++17 /EHsc tools\state_bench\native_reference.cpp /Fe:build\native\reference.exe
python tools\state_bench\bench_win64.py build\native\voidc.exe build\native\reference.exe
```

### macOS Standalone Original Production (2026-12-12)

With the same frozen world input and full output verification, all three groups on Mac run x86-64, single-threaded, under Rosetta, over nine rounds in rotated order, including startup and all decimal output. The medians are 242.861 ms (239.100–244.975) for ordinary C++, 8.788 ms (7.652–9.173) for hand-tuned C++, and 8.833 ms (8.373–10.049) for Void Mach-O. Both C++ paths come from the same `-O3` binary. This case is about 27.5× faster than scanning, and the gap to the hand-tuned version falls within observed variation. Native multi-threaded and cross-scenario performance remain to be measured.

```sh
scripts/build_unix.sh
clang++ -arch x86_64 -std=c++17 -O3 tools/state_bench/native_reference.cpp -o build/native/reference
python3 tools/state_bench/bench_win64.py build/native/voidc-macos build/native/reference --target macos
```

Adding `--min-hand-speedup 10` to the measurement command accepts against the hand-tuned version. The ratio is the hand-tuned C++ median time divided by the Void median time; falling below 10 returns failure. Retesting nine rounds with this threshold gives 255.645 ms for ordinary C++, 9.617 ms for hand-tuned C++, and 10.017 ms for Void, i.e. 25.522× and 0.960× relative to the two, so the threshold returned failure as expected.

### Manually adjusted paired re-test (2026-12-12)

The same x86-64 `clang++ -O3` hand-tuned implementation, fixed seed, and workload. The complete output of all three programs is verified first, then `--hand-only` alternates run order within each pair. Timing includes process startup, index maintenance, decimal encoding of the final state, and writing to the null device.

| Rounds | Hand-tuned C++ median | Void median | Hand-tuned time / Void time | Rounds where Void is faster |
|---:|---:|---:|---:|---:|
| 100 (other heavy load on the same machine) | 37.872 ms | 39.856 ms | 0.950× | 45 |
| 120 (independent retest) | 9.359 ms | 8.669 ms | 1.080× | 102 |

120 The sum of user-mode and kernel-mode CPU time of subprocesses in the measurements has medians of 7.266 ms for C++ and 6.548 ms for Void. The 10× end-to-end threshold failed in both groups. The test machine is Apple Silicon, running under Rosetta, with no fixed background load.

The native-state compiler binds the column offsets of a single query from the query declaration. For terminal dumps, the compiler collects the upper bounds of all u32 values written to each column, directly writes numbers for columns whose upper bounds are less than 10 or 1000, and uses a full u32 conversion for the remaining columns. Each row checks the buffer capacity at once. At runtime, the random number generator supplements an MT19937 output block each time, calculates temper in parallel by four words, and preserves the return order of rand calls. The decimal conversion occupies a 8000-byte read-only table, and the random number output block adds 2496 bytes of runtime storage.

```sh
python3 tools/state_bench/bench_win64.py build/native/voidc-macos build/native/reference --target macos --hand-only --rounds 120 --min-hand-speedup 10
```

## Native Compilation and Comparison

Use the repository's x86-64 assembly host directly. On Linux, replace `voidc-macos` and `.macho` in the example below with `voidc-linux` and `.elf`.

```sh
bash scripts/build_unix.sh
build/native/voidc-macos compiler/state/examples/ratings.void /tmp/ratings.macho
/tmp/ratings.macho
bash scripts/run_state_programs.sh
```

The 2026-12-13 migration comparison covers ratings, stock, and world. Native results are byte-identical to the output of the old generated program in both thread configurations. Native standalone programs are still single-threaded; they no longer generate C++ source files, and the `--threads=2` switch from the old experiments is not provided. The current script checks the first two items against fixed expectations and compares world byte-for-byte against two standalone C++ references. The performance gate runs `scripts/bench_state_hand.sh` separately.

## source code semantics

- Each program declares a private collection addressed by non-negative slot numbers, with all fields as u32. Multiple group-based min/max queries are allowed. Return the winner's tie field, taking the smaller tie in case of a tie. Empty groups return UINT32_MAX, this value is reserved and cannot be written to the tie field.
- `put foods[slot] = (...)` creates or replaces the whole row; `foods[slot].rating = n` updates; `delete foods[slot]` deletes. Writing a field of a nonexistent row, deleting a nonexistent row, or using an out-of-range group number all report errors. Sparse slot numbers consume space proportional to the maximum slot number.
- `each units.x += dx` updates live records simultaneously. The compiler analyzes reads and writes across the whole program; when conditions such as the destination field being visible only at final publication and the speed remaining constant hold, it automatically generates a closed-form update from a global step count and position intercept. Other supported cases execute row by row. Bulk updates to group numbers and tie fields are not yet available.
- `batch 64 print(weakest(rand() % 32))` computes 64 arguments in source order, reads results on a stable index, and preserves output order. Results of ordinary `print` and bulk queries are output after the program completes successfully; the optional top-level final statement `dump` outputs all live rows in slot order and field declaration order.
- This module supports let, assignment, left-closed right-open for, u32 arithmetic, seed, and rand. Each statement is on a separate line. Native compilation requires NASM. C++17 is only used for external reference.

## Historical data of retired C++ launch experiments

The following are the measurement methods and historical results of the old experiments, which cannot be used as a benchmark for the performance acceptance of the current native backend. Game input maintains a fixed seed and operation ratio for the first round. The comparison script rotates five implementations in the same process, five rounds each. Timing includes initialization, all ticks, output buffering, and final state serialization, excluding writing text to the terminal and verification. Each query answer and each final field are checked. For both single-threaded and dual-threaded cases, the median of the generated program is required to be at least faster than ordinary C++ 10 by a certain factor. The hand-optimized version serves as a secondary reference. The ordinary and hand-optimized C++ used for testing are located at tools/state_bench/bench.cpp. The generated program does not reference this file.

| Apple M6 / clang -O3, median of five rounds | Single-threaded ms | Dual-threaded ms |
|---|---:|---:|
| Ordinary C++ scan | 314.512 | 168.718 |
| Hand-written index and bulk movement C++ | 1.333 | 2.923 |
| Generated from world.void | 1.449 | 3.064 |

Behavioral tests for independent problems include the tie and update traces of [FoodRatings](https://leetcode.com/problems/design-a-food-rating-system/) and the historical price correction, latest price, maximum price, and minimum price of [StockPrice](https://leetcode.com/problems/stock-price-fluctuation/). The latter uses upstream sample inputs and expected outputs directly. These two validate the language's expressiveness; performance data comes from the game case. The 10× threshold here applies to fixed synthetic workloads. State programs currently have three native x86-64 targets. General-purpose pointers, exception ordering, native threads, and self-hosting remain to be implemented. For FFI of ordinary integer modules, see the [platform documentation](../../docs/PLATFORMS.md).
