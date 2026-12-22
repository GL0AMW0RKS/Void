# Void User Manual (v0.1)

> Void is a language whose **compiler and runtime are entirely hand-written x86-64 assembly**. Its output is a
> PE32+ executable that does not depend on the C runtime and imports only 8 kernel32 entry points.

## 1. Installation

```bash
git clone <this repo>
cd Void
./scripts/assemble_win64.sh      # requires nasm (or $HOME/.local/bin/nasm)
scripts/build_simple.bat         # Windows: build voidc.exe with link.exe
```

It also runs without Windows: `python3 tools/emu/run_tests.py` executes the same machine code in an emulator.

## 2. The first program

```void
print("hello, void")
```

```bash
voidc examples/01_hello.void
./01_hello.exe
```

## 3. Language Overview

### Values and Variables

```void
n = 42            // integer
f = 3.14          // double-precision float
s = "text"        // string
xs = [1, 2, 3]    // fixed-length integer array
```

A variable's type is determined on its first assignment; there is **no implicit int↔float conversion** (use `to_float` / `to_int`).

### Operator

`+ - * / %`, comparisons `== != < <= > >=`, and `&&`/`||` are not yet available (use nested `if`).

Strings support only `==`, `!=`, and `+` (concatenation).

### Control Flow

```void
if x > 0 {
    print("positive")
} else if x < 0 {
    print("negative")
} else {
    print("zero")
}

while x > 0 { x = x - 1 }

for i in 0..10 { print(i) }      // 0..10 is half-open
loop 3 { print("three") }         // repeat 3 times
break / continue                  // inside a loop
```

### Function

```void
fn add(a, b) {
    return a + b
}

fn double(x) => x * 2             // expression body
```

Recursion and up to 12 parameters are supported; `main` is the implicit entry point.

### match

```void
match n {
    0 {
        print("zero")
    }
    1 {
        print("one")
    }
    _ {
        print("many")
    }
}
```

Branch patterns are integer constants or `_`; the matched expression is evaluated only once.

### Tuple

```void
t = (1, 2, 3)
print(len(t))     // 3
print(t[1])       // 2
t[1] = 9
print((10, 20)[1])   // 20
```

Tuples share the array layout (`[length][elements...]`), so they are bounds-checked as well. Functions can return tuples,
and the call result can also be directly indexed:

```void
fn make_pair(a) {
    return (a, a * 10)
}
print(make_pair(4)[1])   // 40
```

### map

```void
m = map()
m[1] = 10
m[2] = 20
print(m[2])        // 20
print(len(m))      // 2
print(has(m, 2))   // 1
print(m[42])       // 0 (a missing key returns 0)
```

Integer key values, capacity 64, linear probing; string keys are not supported for the time being.

### Error Handling

```void
fn parse(text) {
    if text == "" {
        return err(1)          // failure: error code 1
    }
    return ok(len(text))       // success: carries a value
}

fn run(text) {
    n = parse(text)?           // on error, return from this function immediately
    return n * 2
}

print(is_ok(run("abc")))       // 1
print(err_code(run("")))       // 1
```

`Result` is encoded into an 8-byte slot (`payload<<1 | tag`), with no exceptions and no extra runtime overhead.

### Built-in function

| Name | Description |
|------|------|
| `print(...)` | Print an integer/float/string, with a newline |
| `len(x)` | Number of array elements or string length |
| `abs(n)` | Integer absolute value |
| `sqrt(f)` | Floating-point square root |
| `to_int(f)` / `to_float(n)` | Explicit type conversion |
| `read_line()` | Read a line from stdin (returns an empty string at EOF) |
| `read_file(path)` | Read an entire file as a string (returns an empty string on failure) |
| `write_file(path, s)` | Write a file; returns the number of bytes |
| `argc()` / `argv(i)` | Command-line arguments |
| `ok(n)` / `err(n)` | Construct a Result |
| `is_ok(r)` / `err_code(r)` | Inspect a Result |

### Array

```void
xs = [10, 20, 30]
print(xs[1])      // 20
xs[0] = 5
print(len(xs))    // 3
```

**Bounds checking is enabled by default**: a negative index or an index `>= len` terminates the process with exit code 1.

## 4. Compile-time Diagnosis

Type conflicts, using strings in arithmetic, incorrect number of actual parameters, non-integer conditions, literal division by zero, etc., will all cause compile-time errors.
And provide specific reasons (a total of 10 items).

## 5. Current Limitations (v0.1)

- No dynamic arrays (`push`/`pop`); maps support only integer keys and values; strings cannot be returned from functions
- No `match`; division by zero crashes at runtime; `Result` can hold only integers
- Strings only support concatenation and equality comparison; they do not support slicing or ordering comparison.
- Heap has only 64 KiB (exceeding limit will end with exit code 1), not released
- `argv` does not handle quoted arguments; `read_line()` reads one byte at a time (slow) and is limited to 250 characters
- The toolchain still uses `nasm` + `link.exe` as build seeds (self-hosting is on the roadmap)

## 6. Performance

For the actual test of clang -O2 (the smaller, the better, 1.00 = flatten):

| Workload | Instruction ratio | Cycle ratio |
|------|--------|--------|
| `fib(22)` | 2.17× | 4.06× |
| Recursive division/modulo 20000 | 1.86× | 4.34× |

The cycle ratio is the target metric; register stack expression evaluation, constant folding, DCE, divisor strength reduction, and loop increment read-modify have all been implemented.
