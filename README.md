# Void 1.1

[![CI](https://github.com/GL0AMW0RKS/Void/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/GL0AMW0RKS/Void/actions/workflows/ci.yml)
[![npm version](https://img.shields.io/npm/v/void-lang.svg)](https://www.npmjs.com/package/void-lang)
[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
[![Targets](https://img.shields.io/badge/targets-macOS%20%7C%20Linux%20%7C%20Windows%20%7C%20Web-purple.svg)](docs/PLATFORMS.md)

**A self-contained, statically typed programming language with a zero-LLVM native compiler written in assembly, a 22-module batteries-included standard library, and a built-in Structure-of-Arrays (SoA) state engine.**

> **No LLVM. No C toolchain required. One tiny toolchain targeting macOS (arm64 / x86_64), Linux (x86_64 / arm64), Windows (PE32+ x64), and Web (`--target=web`).**

<!-- TODO: Replace with a 15-second terminal recording GIF (e.g. recorded via vhs or asciinema) showing: voidc new -> voidc run -> voidc build --target=web -->
<!-- ![Void Demo](docs/assets/demo.gif) -->

---

## Why Void? (vs. Rust / Zig / Go)

Modern systems languages force a hard trade-off: **Rust** brings steep borrow-checker friction and multi-minute LLVM builds; **Go** ships a GC runtime and lacks algebraic enums/zero-cost bare-metal control; **Zig** avoids hidden control flow but requires pulling third-party packages for HTTP, TLS 1.3, SQL, or UI.

**Void is designed for instant native compilation, expressive static typing, and zero-dependency full-stack shipping:**

| Capability | **Void 1.0** | Rust | Zig | Go |
|---|---|---|---|---|
| **Compiler Backend** | **Direct native assembly** (`elf.asm` / `pe.asm` / `codegen.asm`, zero LLVM) | LLVM (heavy) | Self-hosted / LLVM | Custom (GC) |
| **Algebraic `enum` + Exhaustive `match` + `Result<T, E>` (`?`)** | **Yes** | Yes | Partial (tagged unions) | No |
| **Built-in Data-Oriented SoA Engine (`state`/`query`/`each`)** | **Yes (first-class syntax)** | External crate (ECS) | Manual | Manual |
| **Batteries-Included TLS 1.3 + HTTP + WS + Embedded SQL + UI** | **Yes (22 stdlib modules)** | External crates | External packages | Partial (no SQL/UI) |
| **Cross-Target Native + Web CLI (`--target=web` / `win`)** | **Built-in single CLI** | Extra targets + wasm-pack | Native only | Native / WASM |
| **IDE Syntax + File Icons Auto-Setup** | **`voidc setup-ide` (8+ IDEs)** | Manual extension | Manual extension | Manual extension |

---

## Benchmarks & Proof (Reproducible)

> Performance limits and benchmark context are documented in [`docs/PERFORMANCE_CEILING.md`](docs/PERFORMANCE_CEILING.md).
> **Measured host:** Apple M6 (arm64), macOS-27.2.1-arm64-arm-64bit · voidc 1.0.0 (native Void), rustc 1.100.0 (0ef1bc386 2026-11-09), go version go1.27.4 darwin/arm64. Median wall-clock time over 20 runs, using a local installed Native ARM64 launcher.

| Benchmark | Void | Rust | Go |
|---|---:|---:|---:|
| Cold compile (hello) | 7.949 ms | 56.250 ms | 29.093 ms |
| Hot compile (hello) | 7.942 ms | 56.092 ms | 28.763 ms |
| Process startup (hello) | 0.765 ms | 0.972 ms | 1.229 ms |
| Primes (N=100) | 0.776 ms | 0.954 ms | 1.260 ms |
| Prime sieve (N=10M) | 74.264 ms | 39.526 ms | 42.449 ms |
| Serial sum (20M) | 3.668 ms | 3.194 ms | 7.059 ms |
| Parallel sum (4×5M) | 1.951 ms | 1.785 ms | 2.967 ms |
| Empty parallel callback (4 shards) | 0.922 ms | 1.038 ms | 1.261 ms |
| Stripped hello size | 37168 B | 376208 B | 2330800 B |

```bash
python3 bench/run.py
VOIDC=/path/to/installed/voidc python3 bench/run.py
```

See [`bench/README.md`](bench/README.md) for the reproducible baseline, algorithm definitions, cache behavior, and measurements. See [`docs/PERFORMANCE_IMPLEMENTATION.md`](docs/PERFORMANCE_IMPLEMENTATION.md) for implemented paths and remaining compiler-port limits.

---

## Compiler Architecture (Under the Hood)

Void is **not** a transpiler wrapper or thin scripting shell. Its native compiler pipeline lives directly in [`compiler/`](compiler/) and emits executable machine code and object formats from scratch:

```text
  .void source
       │
       ▼
  [Parser & Surface Frontend]   compiler/parser.asm, compiler/surface.inc
       │
       ▼
  [Typed Void IR & Passes]      compiler/void_ir.asm, compiler/late_types.inc, compiler/state/
       │
       ▼
  [Native Codegen]              compiler/codegen.asm, compiler/width_codegen.inc
       │
       ├──► ELF64 (Linux)       compiler/elf.asm
       ├──► PE32+ (Windows)     compiler/pe.asm, compiler/win_extern.inc
       ├──► Mach-O (macOS)      compiler/unix/
       └──► Web Target          --target=web
```

- Deep-dive documentation: [`docs/compiler_architecture_asm.md`](docs/compiler_architecture_asm.md) | [`docs/implementation_architecture.md`](docs/implementation_architecture.md) | [`docs/void_specification.md`](docs/void_specification.md)
- Continuous Integration: Every push is verified by [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

---

## Tech Stack

| Layer | Technology |
|---|---|
| Compiler core | Handwritten x86-64 assembly in NASM syntax: parser, semantic checks, optimization passes, native code generation, and PE/ELF/Mach-O writers |
| Unix and ARM64 backend | Void-source front ends under `compiler/unix/lower/`, plus a small assembly syscall layer and a C linking step |
| Runtime | Assembly runtime injected into Win64 PE images; pure Void runtime plus assembly syscalls on Unix; no LLVM, CRT, GC, or unwind tables |
| Standard library | Void modules under `stdlib/std/` |
| Generated programs | Standalone native binaries or Web output; no bundled runtime |
| Build system | Bash build scripts, NASM, MSVC `link.exe` on Windows, and GitHub Actions |
| Tests and benchmarks | Python 3, Unicorn, Capstone, gdb, and C/C++17 reference kernels |
| Packaging | npm package with a Node.js wrapper, GitHub Releases, Inno Setup, macOS `pkgbuild`/`productbuild`/`hdiutil`, and Linux self-extracting `.run` installers |
| Editor support | VS Code extension and TextMate grammar under `vscode-void/` |
| Website (local only) | TypeScript, Vite, Three.js, GSAP, Lenis, and Blender assets under `web/` and `web_void/`; excluded from the source repository |

## Dependencies

### At runtime

- **`voidc` binaries**: standalone. No LLVM, Python, Node.js, C runtime, GC, or compiler toolchain is needed to run the compiler.
- **Generated programs**: native executables; they require only the target OS interface (system calls on Linux/macOS, `kernel32` on Windows, or `libc` when using Unix C interop).
- **npm distribution**: Node.js **>=16** for the npm wrapper declared in `package.json`. The compiler it launches is a native binary.

### Building and testing

| Dependency | Needed for | Notes |
|---|---|---|
| **NASM 2.16+** | Every source build | Not vendored; install it and ensure `nasm` is on `PATH` or set `NASM=/path/to/nasm` |
| **Bash** | Unix build, test, and packaging scripts | Used by `scripts/build_unix.sh`, `scripts/build_lower.sh`, and CI |
| **C compiler (`cc`, Clang or GCC)** | Unix lowerer build and C interop examples | The Win64 compiler is built with MSVC instead |
| **MSVC Build Tools and Windows SDK** (`link.exe`, `kernel32.lib`) | Building `voidc.exe` on Windows | Required for Win64 source builds; see `.github/workflows/ci.yml` |
| **Rosetta 2** | Running the x86-64 host compiler on Apple Silicon | The native ARM64 backend still uses an x86-64 host `voidc` binary; Rosetta 2 is required on arm64 macOS |
| **Node.js >=16** | npm package, JavaScript/TypeScript bindings, optional local website | Not required for the native compiler or its output |
| **Python 3 + `unicorn` + `capstone`** | Emulator test suite and performance benchmarks | Development-only; install with `python3 -m pip install unicorn capstone` |
| **gdb** | Optional Linux debug/crash checks | Used by some CI/diagnostic paths |
| **C++17 compiler** | State-layer benchmark reference programs | Development-only; not part of `voidc` |
| **Inno Setup (`iscc`)** | Building the Windows graphical installer | Release/packaging only |
| **macOS packaging tools** (`pkgbuild`, `productbuild`, `hdiutil`) | Building `.pkg` and `.dmg` installers | Release/packaging only |

---

## Install

### Via npm (macOS, Linux, Windows)

```bash
npm install -g void-lang
voidc version
```

Installing `void-lang` automatically sets up syntax highlighting and `.void` file icons for detected local IDEs (VS Code, Cursor, Windsurf, Antigravity, Trae, Kiro, VSCodium, Vim/Neovim) and registers the `.void` file icon with your OS file manager. Re-run anytime with:

```bash
voidc setup-ide
```

### Native Installers

- **macOS**: Download `Void-1.1.0-macOS.dmg` or `Void-1.1.0-macOS.pkg`
- **Linux**: Download and run `Void-1.1.0-Linux.run`
- **Windows**: Download and run `Void-1.1.0-Windows-x64-Setup.exe`

All installers and standalone compiler binaries are published on [GitHub Releases](https://github.com/GL0AMW0RKS/Void/releases).

### Building from Source

This repository is **source-only**. Prebuilt binaries, installers, vendored build tools, and local backups are intentionally excluded from Git:

| Path or pattern | Included in the repository? | Notes |
|---|---|---|
| `nasm/` | No | NASM is not vendored. Install NASM 2.16+ separately and make sure `nasm` is on your `PATH`. Prebuilt Windows tools under `nasm/` are local only. |
| `build/`, `dist/`, `exe/` | No | Generated build output and staging directories. Recreate them with the build scripts. |
| `*.o`, `*.obj`, `*.exe`, `*.bin`, `*.out` | No | Compiled object files and binaries. |

Build the Unix host compiler from a checkout:

```bash
bash scripts/build_unix.sh
scripts/voidc version
```

Building the Win64 compiler additionally requires NASM and MSVC `link.exe`; the CI workflow in [`.github/workflows/ci.yml`](.github/workflows/ci.yml) shows the exact commands. Users who only need `voidc` should use the npm package or the prebuilt installers above.

---

## Quick Start

```bash
voidc new hello_void
voidc run hello_void
voidc test hello_void
```

```void
import std.math

fn main() -> int {
    name: string = "Void"
    print("Hello from ${name}!")
    print(pow_int(2, 8))
    return 0
}
```

Browse runnable samples in [`examples/`](examples/) (`01_hello.void` through `13_strings.void`, `bindings/`, `polyglot/`).

---

## Language & Standard Library Highlights

- **Strict static typing**: `int`, fixed-width integers (`i8`..`u64`), `float`, `bool`, `char`, `string`, `[T]`, `[T; N]`, `list`, `vec`, typed maps `{K: V}` with `for k, v in m`, tuples, `Result<T, E>` with `?`.
- **Expressive abstractions**: `struct`, `union`, `enum` with payloads and exhaustive `match`, `trait` & `impl Trait for Type`, generic functions/structs with trait bounds, operator overloading, closures, `defer`, `unsafe` + raw pointers.
- **Concurrency & built-in SoA engine**: `async`/`await`, `std.thread` (`parallel_sum`, atomics), and first-class `state`/`query`/`each` Structure-of-Arrays engine.
- **Batteries-included stdlib (22 modules)**: `std.http`, `std.net`, `std.ws` (WebSocket), `std.db` (embedded SQL + transactions + query builder), `std.tls` / `std.tls_client` (TLS 1.3 + X25519 + AES-128-GCM + HKDF + SHA-256), `std.ui` (desktop widgets), `std.file`, `std.fs`, `std.math`, `std.str`, `std.strx`, `std.maps`.
- **Multi-target CLI & FFI**: `voidc build --target=web`, `voidc build --target=win`, C/C++/Rust FFI (`extern fn`, `DLL.load`, `voidc bindings`), `voidc doc`, `voidc pack`.

---

## Documentation

- [Quick Start Guide](docs/QUICKSTART.md)
- [Void 1.0 Complete Guide](docs/VOID_1_0_COMPLETE_GUIDE.md)
- [Language Specification](docs/void_specification.md) & [Syntax Reference](docs/SYNTAX.md)
- [Compiler Architecture (Assembly)](docs/compiler_architecture_asm.md)
- [Platform Support](docs/PLATFORMS.md)
- [Changelog](CHANGELOG.md)

---

## License

Apache-2.0 with Void Runtime & Compiler Output Exception — see [LICENSE](LICENSE) and [NOTICE](NOTICE).
