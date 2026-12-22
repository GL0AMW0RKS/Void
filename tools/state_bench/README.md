# Void Abstract State Experiment (G5 / G8)

The experimental input is in `units.vstate`. A record consists of u32 fields. A declaration specifies the group, score, min/max, and the unique ID that breaks ties in favor of the smallest value. Group numbers are in the range [0, bound); out-of-range values trigger a machine trap. The ID UINT32_MAX is reserved for the empty group. The caller is responsible for uniqueness, ID range, and committing write batches. This format is a standalone research front end.

## reproduce

On Apple Silicon / macOS, run `tools/state_bench/run.sh` from the repository root. The adapters are written in Void and x86-64 assembly and built with NASM and the native linker. C++17 is used only for the external benchmark callers. The script first generates two different state implementations, runs the FoodRatings behavioral tests, and then runs the native benchmarks; temporary directories are cleaned up on exit. Each run reports the five-round median and range for each scheme. To generate the object files for Void's current target separately:

```sh
bash scripts/compile_state_adapter.sh tools/state_bench/units.vstate /tmp/void-state-win --target win64
nasm -f win64 /tmp/void-state-win/plan.asm -o /tmp/void-state-win/plan.obj
```

## Measurement caliber

Set the seed 20261211 to fixed mt19937. 100,000 units, 32 teams, 120 ticks. Every tick, all units are updated x/y, then hp is changed 32 times according to random slots, 16 units are replaced (new unique ID), and 64 random team queries are performed. Timing starts from initialization to the completion of the last query, including indexing, maintenance, random numbers, and thread creation/recycling. Excludes process startup, final destruction, and result verification. Verification compares 7,680 answers and 700,000 final fields item by item. Each scheme rotates in order. Dual threads only split the same batch of read-only queries evenly, and one worker is started every tick. Threads are scheduled by the OS.

Apple M6 / Darwin arm64 / Apple clang 21.0.0 / -O3, median of five rounds this time (ms):

| Implementation | 1 thread | 2 threads |
|---|---:|---:|
| C++ per-query scan | 315.81 | 168.49 |
| C++ per-team ordered set | 14.00 | 16.61 |
| C++ per-team cached best item | 5.65 | 8.13 |
| Declaration-generated plan | 5.73 | 8.15 |

The compiler calculates field offsets and sorting directions according to declarations, packing the score and ID into an ordered 64 bit key. Only one key is stored per group. During insertion, a single comparison is made, and when the current optimal item is deleted, an invalidation flag is set, with reconstruction from the current records occurring before the next batch of queries. Keys for 32 queues occupy 256 bytes. Frequently deleting winners increases the reconstruction cost. Currently, the generator has only this single degradation rule; it does not implement a cost model or adaptive plan selection. The host is responsible for row storage, move loops, and worker threads; the generated header file handles invalidation control, and the generated assembly handles the three leaf operations. The main compiler has not yet integrated this syntax.

The second specification comes from the existing [FoodRatings problem](https://leetcode.com/problems/design-a-food-rating-system/description/). The host maps the names of a fixed menu to lexicographic ranks, and the generator handles max and name-based tie-breaking directly. The example trace, together with winner demotion and clearing tests, verifies behavior only. End-to-end performance data for an independent application is still missing.

## Access order

1. Use the operation traces of real applications to retain query frequency, group size, and winner failure rate. Compare the total time, slowest tick, and additional memory of scanning, caching, and ordered indexing.
2. Establish a private row set in the Void frontend, limiting the observable order of ID, empty groups, duplicate groups, writes, and queries. Map field updates to index maintenance, and complete rebuilding before any read that can observe the state. Use a conservative plan first for mutable pointers or rows exposed via FFI.
3. Implement state operations in the existing parse → generate_code path and launch x64, while also providing options for query plan explanation and fixed plans. Use a scan interpreter to perform step-by-step differences of random operation sequences, then compare the complete Void on the same x86-64 machine with two C++ counterparts. Differential testing and machine proof are two different acceptance gates.

## Merge updates across ticks (G5 / G8)

`tick x += dx, y += dy` declares u32 updates for each logical tick. The generator emits a deferred-update plan in a C++ header: advancing only increments a clock, and each slot stores the tick at which it was last materialized (400,000 extra bytes in this case). The host calls materialize before reading a coordinate or writing a velocity, resets slot times when replacing an entire row, and calls publish when publishing all rows. The u32 multiply-add preserves the wraparound semantics of successive unsigned additions. The generator rejects interdependent updates and updates that write a query key. The actual call sites are currently specified by the benchmark host.

Using the same inputs, compilation options, and timing range as the previous round. The final release is also included in the timing. The median of five rounds is as follows (ms).

| Implementation | Single thread | Two threads |
|---|---:|---:|
| C++ scan, per-tick movement | 315.855 | 167.954 |
| Previous generated-index version, per-tick movement | 5.730 | 8.132 |
| Generated index with deferred movement | 1.067 | 2.487 |
| Hand-written C++ index with deferred movement | 0.929 | 2.718 |

Complete verification follows the item-by-item comparison mentioned above. In addition, it covers reading coordinates midway, changing speed, replacing slots, repeated publishing, and coordinate overflow. In practical applications, if all coordinates are read during collision detection or rendering at each tick, each read incurs an update cost.

## Counterexamples and External Baseline (2026-12-11)

This round of testing makes two predictions: the denser the position observations, the fewer opportunities for merged movements; if most of the time is spent parsing input, optimizing group extrema contributes very little to the entire path. The following data only describes the sampled programs.

### Observation frequency

Run `tools/state_bench/run.sh --observe`. The original random number sequence, updates, and queries are preserved, with full coordinate observations added at a specified interval. The coordinate checksum at each observation is also compared against the step-by-step scan reference. The final state is still compared field by field. The newly generated batch representation stores a position intercept between two full publishes; on replacement, it subtracts the new velocity times the current time, and adds it back on publish. Extra motion state is reduced from one u32 per row to one u32 for the entire set. The applicable constraint is that all position observations go through a full publish, and velocities change only via whole-row replacement during that interval. The benchmark host selects the plan explicitly; there is no automatic cost analysis yet. A separate hand-tuned C++ counterpart was written for this strategy.

| Full-position observation interval | C++ cached queries, immediate movement | C++ batch movement | Generated per-slot timestamps | Generated batch movement |
|---|---:|---:|---:|---:|
| End only | 5.656 | 1.039 | 1.064 | 0.920 |
| 16 ticks | 5.765 | 1.369 | 1.509 | 1.483 |
| 4 ticks | 6.494 | 2.796 | 3.088 | 2.898 |
| Every tick | 8.233 | 8.311 | 9.027 | 8.391 |

Apple M6, single-threaded, five-round median, milliseconds. The measured ranges of the two batch implementations at the end are C++ 0.907–1.058 ms and generated version 0.912–1.066 ms, respectively, and the median ordering is not sufficient to determine a stable lead.

### Upstream JSON program

On Darwin arm64, run `tools/state_bench/external/run.sh`. This requires simdjson (5.4.1 locally); it uses the Homebrew prefix by default, and SIMDJSON_PREFIX can be set. The first run downloads the pinned commit's twitter.json and upstream C++ headers, both verified by SHA-256. VOID_SIMDJSON_FIXTURES can point to a directory containing files with the same names. The upstream two run methods are timed directly. All versions use the same warmed-up simdjson, hot in-memory input, and fixed threshold of 60. Each run parses from scratch and does not reuse the previous document's answer. Nine rounds rotate the order, with 200 iterations per scheme per round, including the score and two string comparisons against an independent DOM reference result. File downloads, I/O, compilation, reference answer computation, and the first warm-up are not timed. [Upstream rules and source](https://github.com/simdjson/simdjson/tree/e341c8b43861b43de29c48ab65f292d997096953/benchmark/top_tweet)

| Scheme | Median per document (µs) | Nine-round range (µs) |
|---|---:|---:|
| Upstream C++ On-Demand | 70.255 | 69.718–71.956 |
| Upstream C++ forward-only | 71.465 | 70.883–72.697 |
| simdjson + extremum operation generated by the experimental front end | 70.440 | 69.402–71.605 |
| Only execute the shared parser.iterate entry point (diagnostic) | 54.749 | 53.742–56.031 |

The experimental host is responsible for field traversal, thresholds, and string output, while the generation operation is responsible for selecting winners according to the number of forwards and reversed line numbers, covering that fixed input. Input boundaries are limited to non-negative forward counts, candidate scores and line numbers representable by u32. Entry timing is an independent probe and cannot be accurately decomposed into summable stages. If aiming for 10 times, the budget for the entire path is only 7.03 µs. The next input processing experiment requires direct measurement of the first scan, verification, and result construction. When changing input formats or using persistent indexes, C++ must simultaneously use the same format or index, considering creation and invalidation costs.

### Chief Compiler Comparison

Rerun `./scripts/run_bench.sh` on the same machine. For two cases simulated on x86-64—fib(22) and recursive div+mod—Void's dynamic instruction counts are 2.17× and 1.86× those of clang -O2 C, respectively. This test is independent of the native wall-clock measurements above. The current results do not yet cover most programs, and there is no computable denominator for overall coverage.
