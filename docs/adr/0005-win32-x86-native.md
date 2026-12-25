# ADR 0005: Windows x86 (32-bit IA-32 / PE32) Native Architecture

- **Status**: Accepted
- **Date**: 2026-12-24
- **Scope**: W0–W9 Native Windows x86 (32-bit) target & host compiler (`--target=win --arch=x86` / `--target=win32`)

## 1. Target Distinction (`win/x86` vs `win/x64`)

| Property | `win/x64` (`--target=win --arch=x86_64`) | `win/x86` (`--target=win --arch=x86` / `--target=win32`) |
|---|---|---|
| CPU ISA | x86-64 (64-bit) | IA-32 + SSE2 (32-bit) |
| COFF Machine | `0x8664` (`IMAGE_FILE_MACHINE_AMD64`) | `0x014C` (`IMAGE_FILE_MACHINE_I386`) |
| Optional Header Magic | `0x020B` (PE32+) | `0x010B` (PE32) |
| Default ImageBase | `0x0000000140000000` | `0x00400000` |
| Pointer Size | 8 bytes | 4 bytes |
| Void `int` Semantics | **64-bit signed** (`RAX`) | **64-bit signed** (`EDX:EAX` register pair, 8-byte stack slots) |
| Void `float` Semantics | 64-bit IEEE-754 (`XMM0`) | 64-bit IEEE-754 (`XMM0` via SSE2) |
| Calling Conventions | Win64 fastcall | `cdecl`, `stdcall` (Win32 API), `fastcall` |
| Standalone Host Binary | `build/native/voidc.exe` (PE32+) | `build/native/voidc-x86.exe` (PE32) |

## 2. Preserving 64-bit `int` Semantics on IA-32

Void's `int` type remains strictly **64-bit signed two's complement** on `win/x86`:
- Every `int` value occupies 8 bytes in memory/stack frames (`[ebp - off]` = low 32 bits, `[ebp - off + 4]` = high 32 bits).
- In registers, the primary 64-bit accumulator is **`EDX:EAX`** (`EAX` = low 32 bits, `EDX` = high 32 bits), with **`EBX:ECX`** as the secondary 64-bit operand pair.
- Arithmetic:
  - `add`/`sub`: `add eax, ecx; adc edx, ebx` / `sub eax, ecx; sbb edx, ebx`
  - `mul`: exact 64-bit two's-complement wraparound via `imul` cross terms + `mul` low×low
  - `div`/`mod`: `__void_i64_div` / `__void_i64_rem` runtime helpers (handles signed division, `INT64_MIN`, truncation toward zero)
  - `shl`/`shr`/`sar`: full 0..63 shift count via `shld`/`shrd` + `>= 32` fast path
  - Comparisons: 64-bit signed (`jl`/`jg` on high word, `jb`/`ja` on low word) and unsigned.

## 3. Win32 ABI & PE32 Layout

- **PE32**: DOS header (`MZ`) → PE signature (`PE\0\0`) → COFF header (`0x014C`) → Optional Header (`0x010B`, 224 bytes, 16 data directories) → Sections `.text`, `.rdata` (32-bit Import Directory + ILT + IAT + strings), `.data`, `.reloc`.
- **Win32 API (`stdcall`)**: Arguments pushed right-to-left on `ESP`; callee cleans stack (`ret imm16`); return in `EAX` (32-bit) or `EDX:EAX` (64-bit).
- **Internal Void functions (`cdecl`)**: Arguments pushed right-to-left (8 bytes per `int`/`float`, 4 bytes per 32-bit pointer); caller cleans stack; callee preserves `EBX`, `ESI`, `EDI`, `EBP`; return in `EDX:EAX` (or `XMM0` for `float`).
