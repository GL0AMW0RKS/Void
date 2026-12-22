# Void 1.0 Language Reference

Void is a statically typed language, with the compiler and standard library included, targeting macOS, Linux, Windows, and the Web. This article organizes all the syntax, standard library interfaces, and toolchain usage of version 1.0 by topic.

---

## I. Basic Grammar

### Annotations and Literals

Single-line comments use `//` or `#`, block comments use `/* ... */`, and documentation comments use `///` (`voidc doc` generates HTML documentation from them).

```void
a: int = 42
h: int = 0xFF
b: int = 0b1010_0101
o: int = 0o755
u: u64 = 18446744073709551615    // Printed as u64 when above the i64 maximum

pi: float = 3.14159
eps: float = 1.5e-3

ch: char = 'A'                   // Single quotes denote a single-byte character
flag: bool = true

name: string = "Void"
msg: string = "Hello, ${name}!"  // String interpolation
raw: string = """
Multi-line text
Preserve line breaks
"""
```

### Variables, Constants, and Types

When declaring a variable for the first time, the type must be explicitly specified; subsequent assignments can just use the variable name. Function parameters and function signatures with return values are also required to specify types.

```void
count: int = 0
count = count + 1

const MAX_CONN: int = 1024
type UserId = int
uid: UserId = 1001
```

The built-in basic types are as follows:

- `int`: 64-bit signed integer (default integer type)
- Fixed-width integers: `i8` `i16` `i32` `i64` (also writable as `int8`..`int64`) and `u8` `u16` `u32` `u64` (`uint8`..`uint64`); assignment, argument passing, and returns truncate to the target bit width, and arithmetic overflow wraps
- `float`: 64-bit double-precision floating point
- `bool`: `true` / `false`
- `char`: 1-byte character
- `string`: UTF-8 string

All type conversions use `as`; there is no implicit numeric conversion. `sizeof(T)` and `alignof(T)` are evaluated at compile time.

```void
n: int = 3.9 as int              // 3
code: int = 'A' as int           // 65
b8: i8 = 300                     // truncated to 44
u8v: u8 = 256                    // truncated to 0

print(sizeof(i8))                // 1
print(sizeof(int))               // 8
print(alignof(int))              // 8
```

`max`, `min`, `sum`, `len`, and `let` are reserved words and cannot be used as variable names. Files that need compatibility with old 0.3 syntax can be wrapped with `// @void03` and `// @end03`, or compiled with `--allow-infer`.

### Operator

Supports ordinary arithmetic (`+ - * / %`), compound assignment (`+= -= *= /= %= &= |= ^= <<= >>=`), increment/decrement (`++ --`), bitwise operations (`& | ^ ~ << >> >>>`), comparison (`== != < <= > >=`), short-circuit logic (`&& || !` or `and or not`), and the ternary expression `cond ? a : b`.

Structs can overload `+ - * / ==` by defining `add`, `sub`, `mul`, `div`, and `eq` in an `impl` block:

```void
struct Vec2 { x: int, y: int }

impl Vec2 {
    fn add(self, o: Vec2) -> Vec2 { return Vec2 { x: self.x + o.x, y: self.y + o.y } }
    fn sub(self, o: Vec2) -> Vec2 { return Vec2 { x: self.x - o.x, y: self.y - o.y } }
    fn mul(self, o: Vec2) -> Vec2 { return Vec2 { x: self.x * o.x, y: self.y * o.y } }
    fn div(self, o: Vec2) -> Vec2 { return Vec2 { x: self.x / o.x, y: self.y / o.y } }
    fn eq(self, o: Vec2) -> int   { return (self.x == o.x && self.y == o.y) ? 1 : 0 }
}

c: Vec2 = Vec2 { x: 3, y: 4 } + Vec2 { x: 1, y: 2 }
print(c == Vec2 { x: 4, y: 6 })  // 1
```

### Control Flow and Pattern Matching

Conditional branches use `if` / `elif` / `else`, and single-statement bodies support colon shorthand. Loops include `while`, `loop N`, and `for` (left-closed, right-open range `a..b` or collection iteration), and support labeled jumps `break label` / `continue label`.

```void
if n > 10 {
    print("big")
} elif n > 0 {
    print("pos")
} else {
    print("non-pos")
}
if n == 0: print("zero")

outer: for r in 0..5 {
    for c in 0..5 {
        if r * c > 6 { break outer }
        if c == 2 { continue }
    }
}
```

`match` can be used both as a statement and as an expression returning a value. It exits after matching the first branch in written order, with no fallthrough. Supports constants, strings, ranges, guard conditions `if`, the wildcard `_`, and enum destructuring:

```void
tag: string = match n {
    0 => "zero",
    1..5 => "small",
    x if x > 100 => "huge",
    _ => "other"
}
```

`defer { ... }` registers cleanup logic that runs in last-in, first-out order before the current function returns:

```void
fn run_job() -> int {
    defer { print("step 1") }
    defer { print("step 2") }    // Runs first
    return 0
}
```

---

## II. Functions, Type Composition, and Memory

### Functions, Closures, and Generics

Functions accept at most 12 parameters and support block bodies and single-line `=>` expression bodies, as well as default parameters, named parameters, and varargs `...` (read with `va_count()` and `va_arg(i)`).

```void
fn add(a: int, b: int) -> int { return a + b }
fn sq(x: int) -> int => x * x

fn greet(name: string, times: int = 1) {
    for i in 0..times { print("Hi " + name) }
}
greet("Bob", times: 2)

fn sum_all(first: int, ...) -> int {
    total: int = first
    for i in 0..va_count() { total += va_arg(i) }
    return total
}

fn divmod(a: int, b: int) -> (int, int) { return (a / b, a % b) }
```

Functions are first-class values with the type `fn(T1, T2) -> R`; anonymous functions can capture outer local variables to form closures:

```void
fn apply(x: int, f: fn(int) -> int) -> int { return f(x) }
factor: int = 10
res: int = apply(4, fn(v: int) -> int { return v * factor })
```

Generic functions and generic structs are monomorphized at compile time, and the type parameters must be specified when instantiating a generic struct:

```void
fn id<T>(x: T) -> T { return x }
struct Box<T> { val: T }
bx: Box<int> = Box<int> { val: 42 }
```

### Structures, Unions, Enumerations, and Traits

In 1.0, structs and unions use reference semantics by default: assignment and argument passing share the underlying object, and `self` in `impl` methods can modify fields directly; call `copy(x)` explicitly when an independent copy is needed.

```void
struct Point { x: int, y: int }

impl Point {
    fn new(x: int, y: int) -> Point { return Point { x: x, y: y } }
    fn move_by(self, dx: int, dy: int) {
        self.x += dx
        self.y += dy
    }
}

p1: Point = Point.new(1, 2)
p2: Point = p1                   // Shares the same instance
p3: Point = copy(p1)             // Independent copy
```

All fields of a `union` share slot 0, `sizeof` is fixed at 8 bytes, and a literal only needs to initialize one field:

```void
union Value {
    i: int,
    f: float,
    s: string
}

u: Value = Value { i: 42 }
u.s = "void"
v: Value = copy(u)
```

`enum` supports payloads, and matching on an enum checks whether the branches are exhaustive:

```void
enum Shape {
    Circle(float),
    Rect(float, float),
    Empty
}

fn area(s: Shape) -> int {
    match s {
        Shape.Circle(r) => { return (r * r * 3.14) as int }
        Shape.Rect(w, h) => { return (w * h) as int }
        Shape.Empty => { return 0 }
    }
}
```

`trait` defines interface constraints; if a method is omitted when implementing `impl Trait for Type`, it is a compile-time error. Generic functions can constrain type parameters with `<T: Trait>` (static monomorphization, no `dyn Trait`):

```void
trait Animal {
    fn legs(self) -> int
    fn name(self) -> string
}

struct Dog { n: int }

impl Animal for Dog {
    fn legs(self) -> int { return 4 }
    fn name(self) -> string { return "dog" }
}

fn describe<T: Animal>(x: T) -> string {
    return x.name()
}
```

### Containers and Map Iteration

```void
// Immutable arrays [T], fixed-length arrays [T; N], and slices
xs: [int] = [10, 20, 30]
fixed: [int; 3] = [1, 2, 3]
sub: [int] = xs[1..3]
for x in xs { print(x) }
for i, x in xs { print(i); print(x) }

// Mutable list and dynamic vector vec
items: list = list(4)
push(items, 100)
items[0] = 200
last: int = pop(items)

v: vec = vec(8)
push(v, 1)
print(len(v))

// JSON object literal
obj: {string: int} = json { "a": 1, "b": 2 }
```

Typed maps support the four combinations `{int: int}`, `{int: string}`, `{string: int}`, and `{string: string}`; the PE and Unix runtime layouts are consistent, and native `for k, v in m` and `for k in m` iteration is supported:

```void
scores: {string: int} = map()
scores["alice"] = 95
scores["bob"] = 88

print(has(scores, "alice"))      // 1
print(scores["alice"])           // 95
print(len(scores))               // 2

for k, val in scores {
    print(k)
    print(val)
}
for k in scores { print(k) }
```

### Error Handling

Fallible functions return `Result<T, E>`, constructed with `ok(v)` / `err(e)`. The caller can use `?` to propagate errors upward automatically, or handle them with `match`, `is_ok(r)`, and `err_code(r)`:

```void
fn safe_div(a: int, b: int) -> Result<int, int> {
    if b == 0 { return err(1) }
    return ok(a / b)
}

fn pipeline(x: int) -> Result<int, int> {
    v: int = safe_div(100, x)?
    return ok(v + 1)
}

r: Result<int, int> = pipeline(0)
match r {
    ok(val) => print(val),
    err(code) => print(code)     // err_code(r): 0 for ok, -1 for err(0)
}
```

### Pointers, Low-level Memory, and Modules

`&x` takes an address, and `*p` dereferences for reading and writing; fixed-width reads and writes at raw addresses go inside an `unsafe` block via `mem.read(addr, size)` (size can be 1/2/4/8) and `mem.write(addr, val)`; `free(x)` returns allocated objects.

```void
x: int = 10
p: int = &x
*p = 25

unsafe {
    mem.write(p, 99)
    val: int = mem.read(p, 8)
    print(val)
}
```

Modules are imported via `import std.xxx` or `import "relative/path.void"`. Paths are normalized and deduplicated automatically, and circular imports are a compile-time error. Top-level symbols are private to the module by default; add `pub` to expose them:

```void
import std.math
import "./lib_shapes.void"

pub fn helper(x: int) -> int { return x + 1 }
pub struct Config { port: int }
```

---

## III. Concurrency and State Engine

### `async` / `await` and Multithreading

`async fn` marks an async function, and `await f(x)` is desugared to `std.thread`'s `thread_start` / `thread_finish` (blocking until the result is available). It is based on `pthread` on Unix and `CreateThread` on Windows PE. `std.thread` also provides `parallel_sum` and atomic operations:

```void
import std.thread

async fn compute(n: int) -> int {
    return n * 2
}

fn main() -> int {
    ans: int = await compute(21)
    print(ans)                   // 42

    total: int = parallel_sum(8, fn(i: int) -> int { return i * i })
    print(total)

    counter: int = 0
    atomic_add(&counter, 5)
    atomic_cas(&counter, 5, 10)
    print(atomic_load(&counter))
    return 0
}
```

### State Tables and Incremental Queries (`state` / `query` / `each`)

For large-scale entity state updates and grouped extreme value queries, Void provides an independent SoA state declaration syntax, and the compiler will automatically choose between a linear scan or a block scan plan and maintain incremental invalidation:

```void
state units(group, id, score, delta)
query best = max(score) by group[64] tie id plan auto   // min or max; plan can be flat / blocks / auto

for i in 0..10000 {
    put units[i] = (i % 64, i, i * 3, 1)
}

each units.score += delta
print(best(0))
delete units[0]
```

---

## IV. Standard Library and Application Development

### Input/Output and Files (`std.io` / `std.file` / `std.fs`)

```void
print("with newline")
write("no newline")
line: string = read_line()
argv: [string] = args()          // argv[0] is the program path; arguments start at 1

write_file("/tmp/a.txt", "line1\nline2\n")
text: string = read_file("/tmp/a.txt")

import std.file
f: File = File.open("/tmp/log.txt", "w")   // Supports r / w / a / r+
f.writeln("hello")
f.put("world")
f.seek(0)
pos: int = f.tell()
f.flush()
f.close()

import std.fs
append_file("/tmp/a.txt", "line3")
insert_at("/tmp/a.txt", 1, "inserted")
replace_line("/tmp/a.txt", 2, "replaced")
delete_line("/tmp/a.txt", 1)
lines: vec = split_lines(read_file("/tmp/a.txt"))
joined: string = join_lines(lines)
```

### Database (`std.db`)

Built-in embedded table storage, supports SQL syntax execution, parameter binding, callback transactions (commit returns 0, rollback does not return 0), and a chained query builder:

```void
import std.db

db: Database = Database.open("/tmp/app.db")
db.execute("""
    CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY,
        name TEXT,
        age INTEGER
    )
""")
db.execute("INSERT INTO users (name, age) VALUES (?, ?)", "Alice", 25)
db.execute("UPDATE users SET age = ? WHERE name = ?", "Alice", 26)
db.execute("DELETE FROM users WHERE id = ?", "", 3)

u: DbRow = db.query_one("SELECT * FROM users WHERE name = ?", "Alice")
print(u.name)
print(u.age)

db.transaction(fn() -> int {
    db.execute("INSERT INTO users (name, age) VALUES (?, ?)", "Bob", 30)
    return 0
})

rows: RowSet = db.table("users")
    .where_gt("age", 20)
    .order_by("age", desc: true)
    .limit(5)
    .get()

rows.each(fn(row: DbRow) -> int {
    print(row.name)
    return 0
})
```

### HTTP Service and TCP Networking (`std.http` / `std.net`)

`std.http` provides route matching (including `:param` path parameters), JSON field extraction, redirects, static directory hosting, and client fetching:

```void
import std.http

app: HttpServer = HttpServer.new(8080)
app.static_dir_set("./public")

app.get("/", fn(req: HttpRequest) -> HttpResponse {
    return HttpResponse.ok("Welcome to Void")
})
app.get("/user/:id", fn(req: HttpRequest) -> HttpResponse {
    return HttpResponse.ok("User: " + req.param)
})
app.post("/api/echo", fn(req: HttpRequest) -> HttpResponse {
    val: string = json_get_str(req.body, "name")
    return HttpResponse.ok("{\"hello\":\"" + val + "\"}")
})
app.get("/old", fn(req: HttpRequest) -> HttpResponse {
    return HttpResponse.redirect("/new")
})

srv: int = tcp_listen(8080)
conn: int = tcp_accept(srv)
app.serve_conn(conn)

resp: string = http_fetch("http://127.0.0.1:8080/")
```

The low-level TCP interface is in `std.net`; besides string send/receive (`tcp_send` / `tcp_recv`), it also provides NUL-safe byte vector send/receive (`tcp_send_vec` / `tcp_recv_vec`):

```void
import std.net

srv: int = tcp_listen(0)
port: int = tcp_port(srv)
cli: int = tcp_connect("127.0.0.1", port)
conn: int = tcp_accept(srv)

buf: vec = vec(4)
push(buf, 0); push(buf, 255); push(buf, 65); push(buf, 0)
tcp_send_vec(cli, buf)

got: vec = vec(4)
for i in 0..4 { push(got, 0) }
n: int = tcp_recv_vec(conn, got, 4)

tcp_close(cli); tcp_close(conn); tcp_close(srv)
```

### WebSocket (`std.ws`)

Implemented handshake upgrade of RFC 6455, Base64, SHA-1, and frame encoding/decoding:

```void
import std.ws

sock: int = ws_connect("127.0.0.1", 8080, "/ws", 42)
ws_send_text(sock, "hello")
reply: string = ws_recv_text(sock)

// Server-side upgrade and frame parsing
upgrade: string = ws_upgrade_response(raw_http_req)
frame: string = ws_frame("hi", 1, 0, 0, 0, 0, 0)
op: int = ws_opcode(frame)
body: string = ws_payload(frame)
```

### Cryptography and TLS 1.3

The standard library comes with a set of cryptography and TLS 1.3 client protocol stack implemented purely in Void:

| Module | Main interfaces |
|---|---|
| `std.crypto` | `sha256_bytes` `sha256_vec` `hmac_sha256` `hmac_sha256_vec` `hex_bytes` |
| `std.aes` | `aes128_expand` `aes128_encrypt_block` `aes_gcm_seal` `aes_gcm_open` |
| `std.curve25519` | `x25519` `x25519_str` |
| `std.kdf` | `hkdf_extract` `hkdf_expand` `hkdf_expand_label` `derive_secret` |
| `std.tls` | `client_hello` `record_hello` `record_encrypt13` `record_decrypt13` `parse_server_hello` `parse_certificate_msg` `handshake_secrets` `traffic_keys` `finished_verify` |
| `std.tls_client` | `tls_hello` `tls_server_finish` `tls_client_finish` `tls_app_send` `tls_app_recv` |

```void
import std.tls_client
import std.net

sock: int = tcp_connect("127.0.0.1", 4433)
h: vec = tls_hello(sock, "localhost", 42)
fin: vec = tls_server_finish(sock, h)
st: vec = tls_client_finish(sock, fin)
tls_app_send(sock, st, payload_bytes)
resp: vec = tls_app_recv(sock, st)
tcp_close(sock)
```

Note: `tls_server_finish` verifies the Server Finished HMAC and the certificate DER structure; 1.0 does not yet include cryptographic verification of the CA root certificate chain.

### Front-End Web Components (`--target=web`)

Use `component`, `props`, `state`, `template`, and `mount` to write reactive web pages, with support for child-component composition and `@click` event binding:

```void
component Badge {
    props label: string
    props tone: string = "info"
    template {
        <span class="badge" data-tone="{tone}">{label}</span>
    }
}

component App {
    state who = "Void"
    state hits = 0
    template {
        <div class="app">
            <h1>Hi {who}</h1>
            <Badge label={who} tone="accent"/>
            <button @click={hits += 1}>hits: {hits}</button>
        </div>
    }
}

mount(App, "#app")
```

Compile directly to standalone HTML + JS with `voidc build --target=web app.void -o web_out`.

### Desktop UI (`std.ui`)

Provides the controls `Window`, `Label`, `Input`, `Button`, `Checkbox`, `RadioGroup`, `Listbox`, `Dropdown`, `TextArea`, and `Dialog`, with `pack()` and `grid(row:, column:, colspan:)` layouts:

```void
import std.ui

win: Window = Window.new("Login", width: 350, height: 200)
Label.new(win, text: "Username:").grid(row: 0, column: 0)
user: Input = Input.new(win).grid(row: 0, column: 1)
user.set_value("admin")

dark: Checkbox = Checkbox.new(win, text: "Dark Mode", checked: true).pack()
Button.new(win, text: "Login").on_click(fn() -> int {
    print("Login: " + user.value)
    return 0
}).grid(row: 2, column: 0, colspan: 2)

win.run()
Dialog.info("Done", "Welcome to Void")
```

### Commonly Used Toolkit

- `std.math`: `min` `max` `clamp` `pow_int` `gcd` `lcm`
- `std.str`: `str_contains` `starts_with` `ends_with` `str_repeat` `join_ints`
- `std.strx`: `str_split` `str_replace` `str_trim` `str_is_int` `str_parse_int` `str_pad`
- `std.bytes`: `byte_char` `byte_at`
- `std.collections`: `vec_sum` `vec_max` `vec_min` `vec_contains` `vec_reverse`
- `std.maps`: `imap_len` `imap_keys` `imap_values` `smap_len` `smap_keys` `smap_values`

---

## Five. External Interoperability and the Command Line

### `extern fn`, C Interop, and `DLL.load`

After declaring `extern fn`, external functions can be called directly. On Unix, `voidc build` links the system libc automatically; on Windows PE, the runtime looks up exported symbols in `kernel32.dll` and then `msvcrt.dll`, and other dynamic libraries are loaded with `DLL.load`.

```void
extern fn getpid() -> int
extern fn abs(x: int) -> int
print(getpid())
print(abs(-42))

user32 = DLL.load("user32.dll")
user32.MessageBox(0, "Hello from Void", "Void", 0)
```

Mixed programming with C / C++ / Rust or exporting cross-language bindings:

```bash
voidc build math.void score.c main.c -o mixed_app
voidc bindings math.void -o bindings_dir
```

### Common `voidc` Commands

```bash
voidc version                                     # Show the version
voidc new my_app                                  # Generate project scaffolding
voidc build [path] [-o out]                       # Compile to a native executable
voidc run [path] [-- args...]                     # Compile and run
voidc test [proj]                                 # Run tests/*.void
voidc doc <path> -o docs_html                     # Generate documentation from /// comments
voidc pack [proj] -o pkg.tar.gz                   # Package the project

# Specify the target platform and architecture
voidc build --target=win app.void -o app.exe
voidc build --target=web app.void -o web_out
voidc build --target=linux --arch=arm64 --emit=object app.void -o app.o
```
