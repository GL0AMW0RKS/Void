# "Lower limit = C++, upper limit = qualitative change" Is it achievable (2026-12-10)

## Let's state the conclusion first

| Goal | Verdict | Explanation |
|---|---|---|
| **Lower bound: no slower than C++** | ✅ Achievable (per scenario; requires sustained investment) | Conditions: AOT + whole-program visibility + no CRT/GC/unwind + own allocator + vectorization. We already have half of these |
| **Upper bound: 2–5× on specific workloads** | ✅ Achievable | SIMD-friendly numeric/data pipelines; the part determined by data structures |
| **Upper bound: qualitative 10× across the board** | ❌ Physically unattainable | Determined by the memory wall; see "Why" below |
| **Upper bound: qualitative change for specific problem classes** | ✅ Achievable (but from **language/library design**, not the optimizer) | Make 'the right data structure' the default choice |

## Why 'Comprehensive 10×' is impossible

1. **Memory Wall**: On modern CPUs, a large amount of code is memory-bound, and peak computing power cannot be utilized. No optimizer can change this.
   DRAM latency (~80ns) and bandwidth. C++ is already close to the hardware limit on this kind of code, there is no 10× room.
2. **Compilers are already mature**: GCC/Clang's `-O3` + PGO + LTO covers SLP/loop transformations/inlining/alias analysis.
   Wanting to systematically win 10× on **general codes** is equivalent to claiming to be able to find the transformation space that has not been found for decades.
3. **Hardware is a common adversary**: On the same machine, the lower bound for both is the same.

**However** — 'qualitative change' can occur from other dimensions (see below).

## Achievable Real Returns Source (Ranked by Cost-Performance Ratio)

| Source | Typical gain | Why we can do it but C++ struggles |
|---|---|---|
| No CRT / no dynamic linking / no unwind | Startup 5–20ms → <1ms | C++ brings a runtime by default; we can have zero startup |
| Whole-program visibility + no aliasing by default | 5–30% | C++ is constrained by separate compilation and strict aliasing rules |
| Own arena allocator (no free) | 10–40% (allocation-heavy workloads) | C++'s `new/delete` must remain compatible with arbitrary libraries |
| Auto-vectorization + SLP + loop transformations | 1.5–4× (numeric kernels) | Requires bypassing C++'s conservative assumptions |
| SoA-by-default data types / string views | 2–10× (data pipelines) | This is **library design**; C++'s `std::string`/`vector` carry historical baggage |
| Bounded super-optimization + optimality certificates (achievable G2 version) | 5–20% on straight-line hot spots, 2× on some small loops | C++ compilers will not perform super-optimization (unbounded compile time) |
| Formal proofs (G3) | **Does not directly speed things up** | But it lets 'aggressive transformations' be enabled safely, indirectly amplifying the items above |

**Key Judgment**: The real 'qualitative change' comes from **language and standard library design choices** (default SoA, arena, zero-copy views,
no exceptions), rather than the optimizer's magic. C++ can't do it not because of technology, but because of the **compatibility burden**.

## Actual Contribution of G2/G3/G5/G8 to Performance

| Goal | Contribution to 'faster than C++' | Honest assessment |
|---|---|---|
| G2 bounded super-optimization + certificates | Medium (5–20% hot spots) | The real value is **safely** enabling aggressive rewrites; it is not a universal speedup |
| G3 formalization | Indirect (unlocks aggressive optimization + trust) | Does not speed anything up by itself; lowers the cost of being 'afraid to optimize' |
| G5 lower-bound measurement | High (guides direction) | Only by knowing how far from the lower bound you are do you know what to optimize |
| G8 bias report | Medium (avoids misjudgment) | Prevents 'thinking it got faster when it actually got slower' |

## Phased measurable objectives (suggested to be included in gate checks)

| Stage | Metric | Current |
|---|---|---|
| Now | `fib(22)` instructions 2.17×, cycles 4.06× (relative to C) | Gap exists |
| Target 1 | Instructions ≤ 1.5×, cycles ≤ 2.5× | Requires register allocation + inlining |
| Target 2 | Cycles ≤ 1.3× (some workloads ≤ 1.0×) | Requires vectorization + allocator |
| Target 3 | Numeric kernels: cycles ≤ 0.7× (i.e. faster than C) | Requires SoA + SIMD + alias information |

Note the first line: **We are now slower than C by 2–4 times**, so the "lower bound C++" is **a goal to strive for**, not the current situation.

## The Realistic Path of 'Qualitative Change'

1. **Data-oriented standard library** (most promising): `Vec<T>` with SoA layout, strings as view + arena,
   map uses open addressing (completed) → makes 'writing correct code' naturally fast
2. **Zero startup time**: Suitable for CLI/toolchain scenarios (our compiler itself is an example)
3. **Limits of Compile-Time Evaluation + Constant Folding** (G2 Reachable Version): Moving Computation to Compile Time
4. **Provable vectorization**: With G3's semantics, you can safely reorder loops into SIMD

**Unrealistic**: Expecting the optimizer to outperform GCC/Clang by an order of magnitude on general code.

## Advice for you

- Write 'faster than C++' as **measurable indicators in different scenarios** (numeric kernel / data pipeline / startup time / allocation-intensive),
  Rather than a single 'overall speed-up of N times'
- Prioritize **data-oriented design for the standard library** (maximum benefit, easiest for users to perceive)
- G2/G3 will be advanced according to the 'achievable version', serving as the infrastructure for 'safely enabling aggressive optimization'.
- Do not use '10×' as a general acceptance standard. 2026-12-13 Revision: 10× can be achieved, but only in algorithm differences
  Holds when the timing window is dominant and the baseline does not know the input pattern; for the 'manually implemented solution with known answers,' the upper bound is approximately
  1.0–1.3×.
