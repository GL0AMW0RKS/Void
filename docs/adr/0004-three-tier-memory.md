# ADR 0004: Three-Tier Unified Memory Architecture (Static SoA + Compiler-Managed Region Stack + Size-Class Slab)

## Status
Accepted (2026-12-13)

## Context
Void targets zero mandatory runtime overhead (**G4**), hardware-bound runtime primitives (**G5**), and complete self-implementation without borrowing external runtimes or garbage collectors (**G9**). A single general-purpose `malloc`/`free` heap introduces per-object metadata, free-list or lock traffic on short-lived temporaries, and poor cache locality; conversely, a pure bump allocator without reclamation exhausts fixed memory on long-running loops, while a pure LIFO stack cannot represent dynamically resizing containers (`vec`) or objects escaping to outer/global scopes.

## Decision
Void adopts a **3-Tier Unified Memory Architecture** across both the Win64 native PE backend (`compiler/tier23.inc`, `compiler/codegen.asm`) and the Unix x86-64/ARM64 backend (`compiler/unix/runtime.void`, `compiler/unix/lower/emit.void`, `compiler/unix/syscalls.S`):

1. **Tier 1 — Compile-Time Static Flat SoA Arena (State Layer)**
   - Declarative `state` / `query` programs (`compiler/state/native_layout.inc`) resolve all column arrays, dirty bitmaps, and block summaries to fixed compile-time offsets in a loader-zeroed virtual arena (`generated_zero_tail`), incurring **0 dynamic allocations and 0 pointer indirections**.

2. **Tier 2 — Goose-Style Compiler-Managed Scoped Region Stack (Escape-to-Stack)**
   - A static escape and allocation analyzer (`t23_analyze_program` on Win64, `rscanstmts` in `compiler/unix/lower/emit.void` on Unix) classifies every function:
     - **Mode 0 (Non-allocating or pointer-escaping)**: Functions that perform zero region-eligible allocations emit **0 prologue/epilogue instructions** (strictly preserving G4/G10 scalar codegen). Functions that store pointers into globals, dereferenced pointers, mutable fields/maps, or `vec`s fall through to Tier 3 so pointers never dangle.
     - **Mode 1 (Scoped Region, Scalar Return)**: Functions returning scalar types (`int`, `float`, `bool`, `Result`, `void`) record the Tier-2 region watermark on entry and restore it in **O(1)** (a single pointer store) on every `return` / `?` / fallthrough exit, reclaiming all intermediate strings, `int_to_str` buffers, slices, arrays, and structs at once.
     - **Mode 2 (Scoped Region, Sliding / Slab Return Promotion)**: Functions returning flat self-contained values (`string` or all-scalar `struct`) compact/slide the returned payload down to the caller's region watermark (`saved_mark > 0`) or evacuate it into a Tier-3 slab block when returning to top-level scope (`saved_mark == 0`), immediately reclaiming all intermediate temporaries.
   - If deep recursion temporarily exceeds the 256 KiB Tier-2 Region Stack Arena, `region_alloc` spills seamlessly into Tier 3.

3. **Tier 3 — Size-Class Slab & O(1) Free-List Allocator (Escaping & Dynamic Containers)**
   - Escaping allocations, closures, string maps, and `vec` headers/buffers allocate from power-of-two size-class bins (`16B .. 512KiB` on Win64 over a 4 MiB virtual zero-tail arena; `16B .. 32KiB` over 256 KiB `mmap` chunks on Unix, with direct `mmap`/`munmap` above 32 KiB).
   - Every slab block carries a 16-byte header (`[magic='SLAB'/'FREE', bin_idx]`), making `free(x)` (`EXPR_FREE = 42`) **O(1), double-free immune, and a safe no-op on static literals or Tier-2 region pointers**.
   - `vec` dynamic capacity growth (`push`) automatically recycles the old backing array into its size-class free-list bin, and `free(v)` on `vec` recycles both the backing array and the 24-byte `vec` header.

## Consequences
- All 16 pinned Win64 runtime skeletons (`check_runtime.py` 16/16), all 14 optimizer machine-code assertions (`check_opts.py` 14/14), and top-level unfreed array limit behavior (`57_heap_limit.void`) remain 100% preserved.
- Verified with **1,000,000+** Tier-3 slab alloc/free operations and multi-megabyte Tier-2 region churn on both Win64 (`99_three_tier_memory.void`) and bare-metal Unix (`scripts/check_native_boundary.sh`).
