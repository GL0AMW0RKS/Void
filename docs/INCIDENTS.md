# Accident Record (2026-12-09 22:20-22:55)

## What happened

While working on "map hashing", I used an interval-replacement script to clean up duplicate labels, and the script deleted `emit_runtime_support` along with the
**runtime code and some compile-time functions**. Several subsequent "fixes" repeatedly overwrote the file, corrupting `compiler/codegen.asm`,
and during that time the 68/68 acceptance status was lost.

## How was it restored?

1. Restored the baseline from `/tmp/codegen.pre-dedup.bak` (11:24);
2. Replayed the changes made since then item by item, running `assemble` + the full test suite at each step:
   - Change array allocation size to an immediate value and clear the reserved data area (Fix two miscompilations in VOID_00194)
   - String comparison: if either side is a string, compare by content + `expr_type_or_symbol/expr_type_full`
   - Floating point: SSE encoder, literals, arithmetic, comparison, `RT_PRINT_FLOAT`, print dispatch
   - Result: encoding and dispatch for `ok/err/is_ok/err_code/?`
   - argv: `RT_ARGC` / `RT_ARG` (and fixed an old bug where the offset was not reloaded before patching)
   - map: `RT_MAP_NEW/SET/GET` (hashed version) + index read/write/`len` dispatch
   - stdin: `RT_READ_LINE` + dispatch
3. Gate fixes: the machine-code assertion in `check_opts` now scans only the **user code region** (runtime constants already contain `imul`,
   which the previous form would misreport); the 16 skeletons in `check_runtime` were rebuilt for the current implementation.

## Current state

    68/68 behavior and rejection cases
     9/9  optimization assertions
    16/16 runtime skeleton assertions
    12/12 runnable examples
    GATE OK

## Backup

- `/tmp/codegen.good.68.bak` — the complete green state after restoration (151907 bytes)
- `/tmp/codegen.pre-dedup.bak` — the old baseline from 11:24
- `/tmp/codegen.good.{61,62,64,65,66,67}.bak` — intermediate states during item-by-item restoration

## Lesson (already written in HANDOFF)

1. **Never use `s.index(start)/s.index(end)` for interval replacement**: if the end point spans multiple functions, it deletes a large block of code.
   Any structural edit must first `assemble`, then run **all** tests, and finally save a backup immediately.
2. You can't use the general script 'deduplicate by tag name' to clean up duplicate tags—it will delete the entire second batch of functions that happen to have the same name.
3. Before each change, `cp` a copy to `/tmp`, and save another copy as `good.N` **the moment the tests are all green**.
