# Changelog

All notable changes to Void are documented in this file.

## [1.1.5] - 2026-12-26

- Add ARM64 SIMD reductions after SROA, predicated SPMD loop vectorization, array-loop fusion, register allocation improvements and floating-point loop optimizations.
- Compress proven non-escaping boolean vectors to one bit per element; add packed fill and count routines.
- Embed the native Mach-O linker in the ARM64 compiler for single-process compile, link and signing, including clean source installations.
- Add coroutine and asynchronous I/O runtime improvements and regression programs.
- Ensure the Linux self-extracting installer cleans its extraction directory, and test the actual Linux x64 download before release.

## [1.1.4] - 2026-12-25

- Fix installed CLI rebuilding root-owned native tools after package installation. Keep installed toolchains immutable, including when development-mode environment variables are set.
- Ship prebuilt macOS ARM64 and x86_64 CLI tools and a universal x64 linker. Verify the actual PKG and Windows Setup installations and exercise read-only Unix installation lifecycle commands in CI.
- Finalize native CLI tools during source and npm installation; improve Windows installer linking and smoke-test status handling.
- Preserve single-statement conditional returns in generated Web JavaScript.

## [1.1.3] - 2026-12-25

- Extend the language syntax audit over native optimized, unoptimized, and cross-architecture paths.
- Correct State entry functions and relocatable return values, lexical scope, closure captures, and Web component lowering.
- Add non-escaping byte-range vector narrowing, zero-filled initialization fusion, strided stores, and SIMD conditional counts.
- Preserve zero-iteration evaluation semantics, large-stride integer induction, and floating-point comparison coercion in optimized loops. Keep affine arithmetic exact modulo 2^64 and prevent zero-initialization fusion across control-flow joins.
- Verify strict native State on Apple Silicon and cross-emitted AArch64 code on Linux x86-64 with the appropriate host.

## [1.1.2] - 2026-12-25

### Fixed
- Linux x86-64 installation: use the actual native-lower symbol count, correct the GNU assembler hash stub, and declare Clang for cross-target runtime builds.
- Linux ELF x86-64: emit unambiguous symbol references for direct calls and function addresses, including names such as `offset`, `eax`, and `rax`; add closure regressions.
- Fix the mixed parallel example using the public `thread_is_worker()` API; accept `--skip-bin` in the Linux ARM64 installer.
- Avoid launching external DLL-diagnostic scans for ordinary macOS ARM64 source. Preserve diagnostics for Windows-only DLL calls.
- Build and test the real Linux native linker in the existing CI job.

### Performance
- The bitwise reduction benchmark can be reduced symbolically rather than scanning all 20 million iterations; its gain does not represent general memory-bandwidth throughput.
- On the same Apple Silicon host, the launcher fix reduced the direct cold hello compilation median from 7.544 ms to 5.672 ms over 40 alternating runs of the installed 1.1.1 kit.

## [1.1.1] - 2026-12-25

### Compiler and platforms
- Fixed macOS x64 native code emission: real stack slots, calls, full runtime symbols, string/global relocation, lazy system imports, and SSE2 reduction macros.
- Added native ARM64 host and linker paths, target and ABI models, IA-32/AMD64/AArch64 instruction selection, extended State VSI support, Win32 PE/COFF generation, and native archive and dynamic-library format work. Feature coverage and dependencies depend on the target and compilation path.
- Expanded the cross-platform differential and regression suites; see `tools/check_u0_u12.py` and `tools/check_zero_legacy.py`.

### Performance
- Phase 0: reproducible 20-run hyperfine benchmarks and Rust/Go reference cases. Apple M6 baseline: cold hello compile 141.947 ms, hot 143.882 ms, startup 1.461 ms, primes (100) 1.114 ms, sieve (10M) 228.985 ms, serial sum 27.328 ms, parallel sum 7.825 ms. Baseline recorded in `bench/baseline.json`.

- Phase 1: prelinked runtime variants, installed-mode scan removal and npm shell symlink. Cold native compilation: 74.127 ms; hot: 71.135 ms.
- Phase 2: fused checked-VIR/Lower host and direct assembler pipe to one compiler-driver invocation. Cold: 44.284 ms; hot: 45.025 ms.
- Phase 3: single-definition integer value IR, local folding/GVN/DCE, explicit phi edge copies, call-aware linear scan, spill/reload, preserved register homes, `--O0`, ARM64 and x86-64 patterns. Serial sum 6.566 ms; parallel sum 2.600 ms; sieve with direct vector runtime operations 77.782 ms.
- Phase 4: explicit CFG immediate dominators, natural back edges, ordinary/nested scalar LICM, power-of-two stride strength reduction, counted reduction loops, four independent packed accumulators, NEON/SSE2 integer sum/product/bitwise/min/max, captured invariant values and range-proven vector loads. Serial sum 3.454 ms; parallel sum 1.894 ms in the isolated measurement.
- Phase 5: lazy Unix worker pool with reusable single-slot queues, futex/ulock waiting, process-exit cleanup and fixed 32-slot pending frame. 1,000 warmed four-shard calls: 29.479 → 2.632 ms median.
- Phase 6: native ARM64 parser and lower self-compiled with the allocating backend; direct Mach-O signed image linker and static ARM64 ELF relocation/linker. Installed full direct-native matrix (20 runs): cold 10.001 ms, hot 9.709 ms, primes (100) 0.788 ms, parallel 1.955 ms, sieve (10M) 77.239 ms. The native linker now supports threaded Mach-O, lazy libSystem imports, multiple Mach-O/ELF objects and an explicit program-entry branch. The native frontend adds legacy inference and strict types, generics, trait and impl methods, patterns, closures, imports, fixed integers, pointers, arrays, maps, tuples, structs, unions, enums, async/await and more. The full-language bootstrap and toolchain paths remain for unported constructs.
- Unix vector index writes within capacity now advance the length, matching the original language behavior on both native architectures.
- Native host and ELF link validation: checksum-verified hello, primes (100), serial reduction and sieve (10M) executables ran on Debian Linux under QEMU 10.0.13. The existing Unix/State and behavior regressions remained green.

- Restored the original pure affine prefix and two-lag recursive optimization on both Unix architectures. 103 deterministic old fixtures passed the actual native ARM64 frontend/linker; original PE 170 passed, 0 failed, 1 TLS case skipped; Unix and independent State projects passed.

- The dedicated State parser now executes natively on Apple Silicon with its existing I/O and serialized VSI ABI; the macOS host is universal. 88 parser/IR/assembly differential comparisons against the x86 bootstrap passed.

## [1.1.0] - 2026-12-21

### Added
- `voidc list` and `voidc stop <name|pid|all>` process management.
- `std.ffi` (dlopen/dlsym), `std.worker` (out-of-process JSON-RPC 2.0), `voidc check --json` diagnostics.
- `std.http`: PUT/DELETE/PATCH, MIME detection, live request logging (`quiet()` / `verbose()`).

### Fixed
- Win64 ABI: 16-byte stack alignment and shadow space for every kernel32 call in `voidc.exe` and in generated PE `RT_EXIT`.
- Register loop header encoding is now fixed-size across NASM 2.16 and 3.x.
- `std.net`: SIGPIPE no longer terminates servers on macOS/Linux.
- CI works on SHA-256 repositories and without `docs/TASKS`.

## [1.0.0] - 2026-12-19

### Language (Frozen 1.0 Surface)
- **Typed map iteration**: `for k, v in m` and `for k in m` for `{int: int}`, `{int: string}`, `{string: int}`, and `{string: string}`, desugared identically across PE x86-64 and Unix x86-64/arm64 (`116_map_for_in`).
- **Unions**: C-style overlapping `union Name { f1: T1, f2: T2 }` with `sizeof == 8`, single-field literal initialization, and `copy(u)` support (`117_union`).
- **Struct & union copy semantics**: Frozen reference-by-default semantics for structs and unions, with explicit value cloning via `copy(x)` (`118_op_overload_copy`).
- **Traits, generic bounds, operator overloading**: `trait`, `impl Trait for Type` with missing-method diagnostics (`105_traits`, `e_trait_missing`), generic function bounds `fn f<T: Trait>` (`109_generic_bounds`, `e_trait_bound`), and struct operator overloading for `+ - * / ==` (`118_op_overload_copy`).
- **Concurrency**: `async fn` and blocking `await f(x)` desugared to `std.thread` fork/join, verified in strict 1.0 mode.
- **Duplicate import normalization**: `compiler/common/project_loader.asm` normalizes path separators and `./` prefixes, skips redundant `__mod_enter`/`__mod_exit` pairs for already-imported modules, and expands the seen-file table to 64 entries.

### Compiler & Runtime
- **Capacity scaling**: Raised compiler function table limit from 128 to 512 across `parser.asm`, `codegen.asm`, and optimizer passes; fixed stale 1024 `call_site_count` truncation (raised to 16384); raised `RT_MARKER` to `0x1000`; raised PE runtime heap from 64 KiB to 256 KiB.
- **Canonical map layout**: Aligned Unix `compiler/unix/runtime.void` int-map (`[cap=64][count]`, 64×16B slots, empty key `-1`) and string-map (`[count]`, 1024×16B slots, empty key `0`) with PE codegen and `std.maps`.
- **Standalone extern symbols**: Exposed `pub extern fn atomic_*` in `std.thread` / `std.thread_win` so PE `--target=win` builds with `std.thread` compile cleanly; verified standalone Unix `extern fn` linking against libc.

### Standard Library & Networking
- **TLS 1.3 end-to-end handshake (`std.tls`, `std.tls_client`, `std.kdf`)**: Fixed RFC 8446 §7.1 `hkdf_expand_label` encoding, implemented RFC 8446 §5.2 `record_encrypt13`/`record_decrypt13` inner ContentType and padding handling, and added `parse_certificate_msg` X.509 DER structure checking. Verified full `TLS_AES_128_GCM_SHA256` + X25519 handshake and encrypted application data exchange against `openssl s_server -tls1_3` (`scripts/check_tls_live.py`).
- **Deterministic E19 gate**: Added `// @requires-env: VAR` skip support to `tools/emu/run_tests.py` so external-service tests (`115_tls_live.void`) skip deterministically without failing the gate.

### Benchmarks, Packaging & CI
- **Anti-optimization G10 benchmarks**: Added `xorshift mix 5000`, `collatz steps 500`, and `sieve primes 1000` to `tools/emu/bench.py` and `tools/goals.py`, separating algorithmic transforms from honest codegen instruction/cycle ratios vs `clang -O2`.
- **Distribution & CI**: Added MIT `LICENSE`, `CHANGELOG.md`, `1.0.0` version bump in `voidc` and `scripts/package.sh`, and expanded `.github/workflows/ci.yml` to cover `ubuntu-latest`, `ubuntu-24.04-arm`, `macos-14`, and `windows-latest`.

## [0.3.0] - 2026-12-14
- Initial self-contained native toolchain (`voidc`, `void-lower`, `void-plan`, `voidas`, `voidlink`), strict type annotations, 20+ stdlib modules, state-layer SoA/query engine, and `--target=web` component compiler.
