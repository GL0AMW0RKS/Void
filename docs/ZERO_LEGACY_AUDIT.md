# Z0: Zero-Legacy Full Fallback & Legacy Path Audit

> **Audit Date**: 2026-12-24
> **Backup Snapshot**: `backups/pre-zero-legacy-20261224.tar.gz`
> **Purpose**: Transparent, line-accurate inventory of every legacy fallback and external-toolchain invocation across `scripts/voidc`, `compiler/`, and `tools/voidlink/`. Nothing is hidden.

---

## 1. `scripts/voidc` Fallback & External Toolchain Entry Points

| # | Location | Current Path | Trigger Condition | Zero-Legacy Target Action |
|---|---|---|---|---|
| 1 | `scripts/voidc:133-155` | Fast-path `arm_host` → fallback to `compile_void` (`voidc-macos`/`voidc-linux`) + `void-lower` | `parser_rc == 77` (unsupported syntax in `native_parser_arm64.void`) or `VOID_BOOTSTRAP_HOST=1` or `-O0` (`-n $opt_suffix`) | Allow `-O0` through native fast path; refuse silent fallback when `VOID_ZERO_LEGACY=1` |
| 2 | `scripts/voidc:164-179` | Native linker (`voidlink-arm64`) bypass when `-n $opt_suffix` (`-O0`) | `-O0` skipped native linker and fell back to `cc` | Remove `-z $opt_suffix` guard so `-O0` uses the exact same native linker |
| 3 | `scripts/voidc:228` | Project manifest parser (`void-lower p`) | `void.project.json` present | Already pure-Void `project.void` (no legacy fallback) |
| 4 | `scripts/voidc:330-340` | `--target=win` (x64) calls `compile_void --target=win`; `--target=win --arch=x86` / `--target=win32` calls `void-win32` | Windows target builds | Pure-Void `void-win32` handles Win32 PE32/COFF32/DLL; Win64 retains PE32+ emitter |
| 5 | `scripts/voidc:379-439` | State `--emit=object` fell back to `"$cc" -c state.S` | `kind == object` on State sources | Use `voidlink --reloc-merge` for native relocatable object merging; refuse `cc` when `VOID_ZERO_LEGACY=1` |
| 6 | `scripts/voidc:455-485` | `lower_source` falls back to `compile_void` + `cc -c` | `parser_rc == 77` or `object_rc == 77` or non-ARM64 host | Refuse `compile_void`/`cc` fallback when `VOID_ZERO_LEGACY=1` |
| 7 | `scripts/voidc:494-548` | `bindings` & `proofs` invoke `compile_void` + `void-lower` | `cmd == bindings` or `--proofs` | Already pure-Void `bind.void` / `proof.void`; route VIR generation through `arm_host` when available |
| 8 | `scripts/voidc:560` | `syscalls.S` assembled with `"$cc" -c` | Runtime linked for foreign/untemplated target | Prebuilt `syscalls-arm64.o` / `syscalls-elf-arm64.o` used in native link; refuse `cc` when `VOID_ZERO_LEGACY=1` |
| 9 | `scripts/voidc:568-575` | Static archive `ar rcs` fallback | Non-ARM64 or `VOID_SYSTEM_LINK=1` | Native `voidlink --archive` handles ELF GNU & Mach-O BSD archives |
| 10 | `scripts/voidc:617-638` | Shared library & executable `"$driver"` (`cc`/`c++`/`swiftc`) fallback | `--emit=shared` or mixed C/C++/Rust/Swift inputs | Native `--elf-shared` (`ET_DYN`) & `--macho-dylib` (`MH_DYLIB`) for pure-Void shared libs; refuse system linker for pure-Void when `VOID_ZERO_LEGACY=1` |

## 2. `compiler/unix/native_parser_arm64.void` Exit-77 Fallback Audit

- `np_unsupported()` (`exit(77)`, line 109) is triggered for:
  - Unrecognized escape sequences / malformed literals (lines 132, 136, 178, 193, 203, 205, 217)
  - Unsupported type/generic/vararg/array-size constructs (lines 326, 335, 377, 401, 598)
  - Windows-only PE constructs (`DLL.load` / Win32 desktop UI) — explicitly diagnosed on non-Windows targets (Z12).

## 3. `compiler/state/arm64/` Audit

- **Z6**: `vsi_native.void` now implements all extended `SI_*` opcodes `1..49` (F64/F32, aggregates, HFA/HVA, SRET, dynamic varargs, vectors).
- **Z7**: `voidlink --reloc-merge` merges State relocatable objects natively.
- **Z8**: `state_frontend.void` + `state_frontend_io_arm64.S` + `vsi_native.void` use dynamic `realloc` capacity (up to 1M records / 4096 vregs / 16384 blocks), eliminating the 64/256/4096 assembly fallback.
