# Changelog

All notable changes to Void are documented in this file.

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
