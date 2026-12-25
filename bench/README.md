# Reproducible performance benchmarks

Run from the repository with NASM, a native C toolchain, Python 3, hyperfine, Rust, and Go installed:

```sh
python3 bench/run.py
python3 bench/run.py --quick
```

`build/bench/results.json` records the machine, OS, compiler versions, wall-clock samples and medians. `build/bench/report.md` contains the Markdown table. The full run uses 20 samples; quick mode uses 5. Cold Void compilation clears `~/.cache/void` before every sample; hot compilation uses three warmups. Runtime measurements use five warmups and hyperfine `-N`, without shell startup. The hello executable measures process startup separately. `VOIDC=/path/to/voidc` allows the installed launcher to be measured. Rust uses `rustc -C opt-level=3`; Go uses default `go build` (its ordinary build cache is retained). Stripped sizes are measured in bytes.

`primes_100` copies the original README example (trial division). `primes_1e7` is an actual sieve using integer marks. Both sum cases reduce the same 20 million integer terms, `i ^ (i >> 3)`; the parallel case divides them into four equal shards. The newer symbolic reduction pass can calculate this specific pure bitwise sum in O(log N) rather than visiting every term. These results therefore measure end-to-end optimized execution, not general SIMD or memory-bandwidth throughput. The empty case uses four shards (one caller plus three workers in Void and Rust, three goroutines in Go). Every executable is checked against the same expected output before measuring.

Absolute wall-clock results depend on the machine and load. Compare on the baseline machine for optimization claims; these results are measurements, not pass/fail gates.

## Phase 0 baseline

- **machine:** arm64
- **os:** macOS-27.2.1-arm64-arm-64bit
- **cpu:** Apple M6
- **voidc:** voidc 1.0.0 (native Void)
- **rustc:** rustc 1.100.0 (0ef1bc386 2026-11-09)
- **go:** go version go1.27.4 darwin/arm64
- **hyperfine:** hyperfine 2.0.0
- **runs:** 20

| Benchmark | Void | Rust | Go |
|---|---:|---:|---:|
| Cold compile (hello) | 141.947 ms | 56.072 ms | 29.933 ms |
| Hot compile (hello) | 143.882 ms | 55.812 ms | 29.030 ms |
| Process startup (hello) | 1.461 ms | 1.743 ms | 1.244 ms |
| Primes (N=100) | 1.114 ms | 1.065 ms | 1.253 ms |
| Prime sieve (N=10M) | 228.985 ms | 42.984 ms | 42.630 ms |
| Serial sum (20M) | 27.328 ms | 3.119 ms | 6.901 ms |
| Parallel sum (4×5M) | 7.825 ms | 1.701 ms | 2.792 ms |
| Empty parallel callback (4 shards) | 0.851 ms | 1.067 ms | 1.256 ms |
| Stripped hello size | 37104 B | 376208 B | 2330800 B |

## Latest installed build (20 runs)

| Benchmark | Void | Rust | Go |
|---|---:|---:|---:|
| Cold compile (hello) | 10.001 ms | 56.024 ms | 29.042 ms |
| Hot compile (hello) | 9.709 ms | 56.027 ms | 28.511 ms |
| Process startup (hello) | 0.782 ms | 1.172 ms | 1.274 ms |
| Primes (N=100) | 0.788 ms | 0.979 ms | 1.192 ms |
| Prime sieve (N=10M) | 77.239 ms | 41.789 ms | 43.688 ms |
| Serial sum (20M) | 3.805 ms | 3.054 ms | 6.982 ms |
| Parallel sum (4×5M) | 1.955 ms | 1.693 ms | 2.897 ms |
| Empty parallel callback (4 shards) | 0.866 ms | 0.985 ms | 1.245 ms |
| Stripped hello size | 54096 B | 376208 B | 2330800 B |

The source baseline is preserved in `baseline.json`; the same cases measured through the installed shell symlink are in `latest.json`. All six workloads use the native ARM64 checked-VIR compiler and direct Mach-O linker. These figures are medians, not guaranteed maxima.

The thread pool is measured inside a single already-started process, rather than conflating it with OS process startup:

```sh
voidc build bench/cases/pool_repeat.void -o build/bench/pool_repeat
./build/bench/pool_repeat
```

The first two lines are 6 and 6000. The final line is nanoseconds for 1,000 warmed calls. On the measured host, five repetitions gave 29.479 ms median with the original thread-per-call implementation and 2.632 ms with the pool before direct threaded linking. The native threaded linker measurements are recorded separately in PERFORMANCE_IMPLEMENTATION.md.
