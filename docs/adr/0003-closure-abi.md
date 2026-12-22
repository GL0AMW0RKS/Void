# ADR-0003: Function Values and Closure ABI

## Context
Void needs first-class function values (`f: fn(int) -> int = add_one`) and closures that capture outer locals (`fn make_adder(n: int) -> fn(int) -> int { return fn(x) => x + n }`) while keeping the calling convention identical to normal functions.

## Decision
1. **Heap Representation**: Every function value or closure is a pointer to a heap-allocated block (`RT_ALLOC`) matching tuple layout:
   - `[0]`: `cap_count + 1` (slot count header, compatible with `EXPR_INDEX` bounds checking)
   - `[8]`: code address of the target function (`lea rax, [rel fn]`)
   - `[16 + i*8]`: captured value `i` (`0 <= i < cap_count`)
2. **Calling Convention**:
   - Regular arguments follow Microsoft x64 (`rcx, rdx, r8, r9`, stack args at `[rsp+32+]`).
   - The hidden closure/environment pointer is passed in **`r11`** (volatile Win64 register unused by Win64 argument passing and unused by kernel32 stubs, which use `r10d`).
   - Indirect call sequence: pop args into `rcx..r9`, pop closure pointer into `r11`, `mov rax, [r11 + 8]`, `call rax`.
   - Normal functions ignore `r11`, so any top-level function can be called directly or indirectly via a 0-capture closure object without a thunk.
   - Closures emit `STMT_LOAD_ENV` at entry (`mov rax, r11; store __env`) and read captures via `__env[1 + i]`.

## Consequences
- Zero runtime type information; uniform 64-bit word representation.
- Returned closures outlive their enclosing stack frame safely because captures are copied onto the heap.
- Zero overhead on direct function calls.
