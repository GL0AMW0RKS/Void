# Void Syntax Demonstration (examples/syntax)

> All examples are written in the **current syntax** (mandatory type annotations, immutable arrays + `list`, fixed-width integers, `File` objects)
> and are compiled, run, and compared against expected output by `scripts/check_syntax_examples.sh`.

## How to run

```bash
# Verify all examples in one pass (compile + run + compare against .expected)
bash scripts/check_syntax_examples.sh

# Single example: build with the full language compiler (Windows PE)
voidc build examples/syntax/01_types.void 01_types.exe

# On macOS/Linux, use the native CLI (arm64/x86_64)
scripts/voidc build examples/syntax/01_types.void -o 01_types
scripts/voidc run   examples/syntax/01_types.void
```

## Document List

| File | Coverage |
|---|---|
| `00_all_features.void` | **Full feature tour**: goes through all 11 topics (542 lines of output) |
| `01_types.void` | Type annotations, int/u64/float/string/char/bool, fixed-width integer truncation, `sizeof`/`alignof`, `const`, `as` conversions |
| `02_operators.void` | Arithmetic/modulo/compound assignment, bitwise operations, shifts, decimal/hex/binary/octal literals, comparisons, `and/or/not`, ternary, short-circuiting |
| `03_control.void` | `if/elif/else`, single-line `if` with a colon, `while`, `for i in a..b`, `loop N`, `break`/`continue`, labeled loops |
| `04_functions.void` | Block-body and expression-body functions, default arguments, named arguments, variadic arguments, generic functions, generic structs, closures, recursion |
| `05_structs.void` | Struct declarations/nesting/literals, `impl` methods (including mutating `self`), fields of struct array elements |
| `06_enums.void` | Enums, explicit values, payload enums `Circle(float)` + destructuring `match`, range/guard/string matching |
| `07_collections.void` | Immutable arrays `[int]`, mutable `list` (push/pop), slicing, typed `map`, tuples, `for-in` |
| `08_errors.void` | `Result`, `ok`/`err`, `is_ok`/`err_code`, `?` propagation, matching by error code |
| `09_memory.void` | `&x` / `*p` / `*p = v`, top-level pointer writes, `unsafe` + `mem.read/write`, little-endian observation, `sizeof`/`alignof` |
| `10_files.void` | `write_file`/`read_file`, the three modes of `File.open`, `put`/`writeln`/`tell`/`seek`/`flush`/`close`, `std.fs` line operations |
| `11_modules.void` | `import std.math/str/collections`, `import "local file"`, `pub` visibility |
| `lib_shapes.void` | Local library imported by `11_modules.void` (`pub` items + private helper functions) |

## Syntax rules you must know when writing code

1. **Every variable declaration must specify a type**: `n: int = 42`. `n = 42` is a direct error.
2. **A function that returns a value must declare `-> type`**: `fn f() { return 1 }` is an error.
3. **`max` / `min` / `sum` / `len` are reserved words** and cannot be used as variable names (`len(...)` still works as a function call).
4. **Arrays are immutable**: after `nums: [int] = [...]`, you cannot do `nums[0] = x`; use `list` if you need mutability.
5. **Tuples can hold only integers**: `t: tuple = (7, 8, 9)`; extracting elements from a mixed-type tuple yields garbage values.
6. **Typed maps do not yet support `for k, v in m`** (reports conflicting types); read them using known keys.
7. **Structs have reference semantics**: after `b: P = a`, changing `b.x` also changes `a`; the same applies to function arguments.
8. **`write` writes only to stdout**; to write a file, use `write_file(path, content)` (a **statement**, not something that can be embedded in an expression).
9. **A `File` must be `flush()`ed after writing**; otherwise reopening it in the same process will not read the content.
10. **`err_code(ok(x)) == 0`**; `err(...)` returns `-1` to distinguish the case of "an error whose error code is 0".
11. **`?` can be used only on `Result`**: `v: int = load(id)?`; on failure, it automatically returns the error.
12. **Untyped literals above `i64::MAX` are printed as `u64`**: `print(18446744073709551615)`.

## Known limitations (actually encountered when writing examples)

| Symptom | Status |
|---|---|
| Tuple return type `fn f() -> (int, int)` is a syntax error | Not supported |
| Extracting a non-integer element from a heterogeneous tuple `(1, "a")` yields a garbage value | Not supported |
| `for k, v in m` on a typed map | Reports conflicting types |
| `as` after a function call, as in `err_code(r) as int` | Syntax error |
| Programs with `extern fn` on the Windows PE target | codegen failed (only the unix lower is supported) |
| `std.thread` | Unix path only; importing it for the PE target fails immediately |
