#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
case "$(uname -s)" in
    Darwin) compiler=build/native/voidc-macos; target=macho; flags=(-arch x86_64);;
    Linux) compiler=build/native/voidc-linux; target=elf; flags=(-m64);;
    *) exit 2;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$compiler" examples/mixed/math.void "$tmp/math.$target.o"
"${CC:-cc}" "${flags[@]}" -O2 -c examples/mixed/score.c -o "$tmp/score.o"
ar rcs "$tmp/libscore.a" "$tmp/score.o"
"${CC:-cc}" "${flags[@]}" -O2 examples/mixed/main.c "$tmp/math.$target.o" "$tmp/libscore.a" -o "$tmp/mixed"
"$tmp/mixed"
"$compiler" compiler/state/examples/world.void "$tmp/world.$target"
"$tmp/world.$target" > "$tmp/world.txt"
python3 - "$tmp/world.txt" <<'PY'
import hashlib, pathlib, sys
digest = hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest()
assert digest == "72cdc4024b884a41e8a576042704366ddafacca1a3b750fef1f5367e5f366ecb", digest
print("world output verified", digest)
PY

# Invoke the same state twice, including a failed call before re-entry.
"$compiler" compiler/state/examples/world.void "$tmp/world.$target.o"
cat >"$tmp/state.c" <<'C'
extern int void_run_units(int);
int main(void) {
    return void_run_units(-1) != 1 || void_run_units(1) || void_run_units(1);
}
C
"${CC:-cc}" "${flags[@]}" -O2 "$tmp/state.c" "$tmp/world.$target.o" -o "$tmp/state"
"$tmp/state" > "$tmp/repeated"
cat "$tmp/world.txt" "$tmp/world.txt" | cmp - "$tmp/repeated"

# An external call can mutate hidden state even when its arguments repeat.
cat >"$tmp/effects.void" <<'VOID'
extern fn effect(x: int) -> int
fn relay(n: int) -> int {
    total: int = 0
    for i in 0..n { total = total + effect(1) }
    return total
}
fn observe(n: int) -> int {
    total: int = 0
    for i in 0..n { total = total + relay(1) }
    return total
}
VOID
cat >"$tmp/effects.c" <<'C'
#include <stdint.h>
static int64_t calls;
int64_t effect(int64_t x) { return calls += x; }
extern int64_t observe(int64_t);
int main(void) { return observe(10) != 55 || calls != 10; }
C
"$compiler" "$tmp/effects.void" "$tmp/effects.$target.o"
"${CC:-cc}" "${flags[@]}" -O3 "$tmp/effects.c" "$tmp/effects.$target.o" -o "$tmp/effects"
"$tmp/effects"
echo "external effects verified"

# Real host execution, including the SSE4.1 max path when available.
cat >"$tmp/tune.void" <<'VOID'
state rows(g,id,score,z)
query best = max(score) by g[1] tie id plan blocks
for i in 0..16384 { put rows[i] = (0,i+23,0,0) }
for step in 0..128 {
    rows[16000+step].score = 4294967295
    each rows.score += z
    print(best(0))
    rows[16000+step].score = 0
}
delete rows[0]
print(best(0))
put rows[0] = (0,65535,0,0)
each rows.score += z
print(best(0))
rows[0].id = 23
each rows.score += z
print(best(0))
VOID
"$compiler" "$tmp/tune.void" "$tmp/tune.$target"
if "$tmp/tune.$target" > "$tmp/tune.txt"; then
    :
else
    status=$?

    echo "Native tuning execution failed: exit=$status"
    echo "Host architecture: $(uname -m)"

    if [ "$(uname -s)" = "Linux" ]; then
        echo "========== CPU FEATURES =========="
        lscpu

        echo "========== EXECUTABLE INFO =========="
        file "$tmp/tune.$target"

        if command -v gdb >/dev/null 2>&1; then
            echo "========== GDB DIAGNOSTICS =========="

            gdb -batch \
                -ex "set pagination off" \
                -ex "set disassembly-flavor intel" \
                -ex "run" \
                -ex "info registers" \
                -ex "info proc mappings" \
                -ex "x/128bx (\$pc & ~0xfff)" \
                -ex "x/40i (\$pc & ~0xfff)" \
                -ex "x/32bx \$pc-16" \
                -ex "x/12i \$pc" \
                -ex "x/16gx \$rsp" \
                -ex "bt" \
                --args "$tmp/tune.$target" || true
        fi
    fi

    exit "$status"
fi
python3 - "$tmp/tune.txt" <<'PY'
import pathlib, sys
answers = list(map(int,pathlib.Path(sys.argv[1]).read_text().splitlines()))
assert answers == list(range(16023,16151)) + [24,24,23], answers
print("native max, deletion and restored tie invariant verified")
PY

"$compiler" compiler/state/examples/pools.void "$tmp/pools.$target"
"$tmp/pools.$target" > "$tmp/pools.txt"
python3 - "$tmp/pools.txt" <<'PY'
import pathlib, sys
expected = ''.join(f'{i+64}\n' for i in range(4096))
expected += ''.join(f'{i%64}\n{i}\n{i+65536 if i<4096 else i}\n' for i in range(65536))
assert pathlib.Path(sys.argv[1]).read_bytes() == expected.encode()
print("64 pools, all winners and final state verified")
PY

# SysV calls land on the argument shuffle, internal calls skip it.
cat examples/mixed/affine.void > "$tmp/affine.void"
cat >> "$tmp/affine.void" <<'VOID'
fn backwards(n: int) -> int {
    total: int = 0
    for i in 0..n { total = total + wrapped(15 - i) }
    return total
}
VOID
cat > "$tmp/affine.c" <<'C'
#include <stdint.h>
extern uint64_t wrapped(int64_t), backwards(int64_t), series(int64_t);
int main(void) {
    uint64_t sum = 0;
    for (int n = -10; n <= 15; ++n) {
        uint64_t v = 17;
        for (int j = 0; j < n; ++j) v = 13*v + 5*j - 7;
        if (wrapped(n) != v + 27) return 1;
        sum += v + 27;
    }
    return backwards(26) != sum || series(INT64_MIN) != 9 ||
           series(INT64_MAX) != UINT64_C(4611686018427387931);
}
C
"$compiler" "$tmp/affine.void" "$tmp/affine.$target.o"
"${CC:-cc}" "${flags[@]}" -O3 "$tmp/affine.c" "$tmp/affine.$target.o" -o "$tmp/affine"
"$tmp/affine"
echo "affine exports and internal calls verified"

# async/await: `async fn` is a marker, `await f(x)` starts a worker and joins it.
cat >"$tmp/async.void" <<'VOID'
// @void03
import std.thread
async fn work(n: int) -> int {
    return n * 2
}
fn main() -> int {
    print(await work(21))
    return 0
}
VOID
scripts/voidc build "$tmp/async.void" -o "$tmp/async_bin" >/dev/null
[ "$("$tmp/async_bin")" = "42" ]
echo "async/await verified"

# ELF x86-64 assembler must interpret register-like and reserved identifiers
# as function symbols, including function addresses passed into closures.
cat >"$tmp/closure_symbols.void" <<'VOID'
import std.thread
fn eax(i:int) -> int { return i+10 }
fn rax(i:int) -> int { return i+20 }
fn offset(k:int) -> fn(int) -> int { return fn(i)=>i+k }
print(eax(1))
print(rax(2))
print(parallel_sum(4,eax))
print(parallel_sum(4,rax))
print(parallel_sum(4,offset(9)))
VOID
for mode in opt O0; do
    if [[ $mode == O0 ]]; then options=(--O0); else options=(); fi
    scripts/voidc build ${options[@]+"${options[@]}"} "$tmp/closure_symbols.void" -o "$tmp/closure_symbols" >/dev/null
    [[ $("$tmp/closure_symbols") == "$(printf '11\n22\n46\n86\n42')" ]]
done
echo 'native reserved-name calls and captured closure callbacks verified'

# X25519 (RFC 7748): Alice/Bob key exchange must agree on the shared secret.
cat >"$tmp/x25519.void" <<'VOID'
// @void03
import std.curve25519
import std.crypto
fn hexval(c: int) -> int {
    if c >= 48 && c <= 57 { return c - 48 }
    return c - 87
}
fn hexvec(s: string) -> vec {
    v = vec(len(s) / 2)
    for i in 0..len(s) / 2 { push(v, hexval(char_at(s, i * 2)) * 16 + hexval(char_at(s, i * 2 + 1))) }
    return v
}
alice = hexvec("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
bob = hexvec("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb")
base = vec(32)
for i in 0..32 { push(base, 0) }
base[0] = 9
ap = x25519(alice, base)
bp = x25519(bob, base)
s1 = x25519(alice, bp)
s2 = x25519(bob, ap)
ah = hex_bytes(ap)
sh1 = hex_bytes(s1)
sh2 = hex_bytes(s2)
print(ah)
print(sh1)
print(sh1 == sh2)
VOID
scripts/voidc build "$tmp/x25519.void" -o "$tmp/x25519_bin" >/dev/null
expect_x="8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a
4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742
1"
[ "$("$tmp/x25519_bin")" = "$expect_x" ]
echo "x25519 key exchange verified"

# Standalone exe with libc extern fn (no separate C object needed).
cat >"$tmp/ext_libc.void" <<'VOID'
extern fn getpid() -> int
extern fn abs(x: int) -> int
print(getpid() > 0)
print(abs(0 - 42))
VOID
scripts/voidc build "$tmp/ext_libc.void" -o "$tmp/ext_libc_bin" >/dev/null
[ "$("$tmp/ext_libc_bin")" = "$(printf '1\n42')" ]
echo "standalone extern fn verified"

# Native POSIX TCP + HTTP WebApp server verified with curl.
cat >"$tmp/http_srv.void" <<'VOID'
import std.http
app: WebApp = WebApp.new(18091)
app.get("/ping/:who", fn(req: HttpRequest) -> HttpResponse {
    return HttpResponse.ok("pong:" + req.param)
})
app.start(1)
VOID
scripts/voidc build "$tmp/http_srv.void" -o "$tmp/http_srv_bin" >/dev/null
"$tmp/http_srv_bin" &
srv_pid=$!
body=""
for _ in 1 2 3 4 5 6 7 8 9 10; do
    body=$(curl -sS http://127.0.0.1:18091/ping/void 2>/dev/null) && break
    sleep 0.1
done
wait "$srv_pid"
[ "$body" = "pong:void" ]
echo "native POSIX HTTP WebApp verified"

# Machine-readable JSON diagnostics (voidc check --json)
cat >"$tmp/bad_diag.void" <<'VOID'
fn main() -> int {
    return no_such_var
}
VOID
diag_json=$(scripts/voidc check --json "$tmp/bad_diag.void" || true)
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["ok"] is False and d["diagnostics"][0]["code"]=="E0025" and d["diagnostics"][0]["line"]>=2' "$diag_json"
echo "JSON diagnostics verified"

# Dynamic C ABI loading without external compilers (std.ffi)
cat >"$tmp/ffi_test.void" <<'VOID'
import std.ffi
fn main() -> int {
    lib: SharedLib = SharedLib.open("/usr/lib/libSystem.B.dylib")
    if lib.is_open() == 0 {
        lib = SharedLib.open("libc.so.6")
    }
    p_len: int = lib.sym("strlen")
    print(ffi_call_str_int(p_len, "void-ffi"))
    lib.close()
    return 0
}
VOID
scripts/voidc build "$tmp/ffi_test.void" -o "$tmp/ffi_bin" >/dev/null
[ "$("$tmp/ffi_bin")" = "8" ]
echo "std.ffi dynamic loader verified"

# Out-of-process polyglot Worker IPC (std.worker)
cat >"$tmp/worker_test.void" <<'VOID'
import std.worker
fn main() -> int {
    w: Worker = Worker.new("python3 -c 'import sys,json; r=json.load(sys.stdin); print(r[\"params\"][0]+r[\"params\"][1])'")
    print(w.rpc("add", "[20,22]"))
    return 0
}
VOID
scripts/voidc build "$tmp/worker_test.void" -o "$tmp/worker_bin" >/dev/null
[ "$( "$tmp/worker_bin" | tr -d '[:space:]' )" = "42" ]
echo "std.worker out-of-process IPC verified"

# Native host execution of all 13 examples + closures/string-map/large-struct (ARM64 on Apple Silicon)
for ex in examples/[0-9][0-9]_*.void; do
    stem=$(basename "$ex" .void)
    scripts/voidc build "$ex" -o "$tmp/ex_$stem" >/dev/null
    case "$stem" in
        05_files) (cd "$tmp" && "$tmp/ex_$stem" "$tmp/ex05_out.txt" >/dev/null) ;;
        08_args)  [ "$("$tmp/ex_$stem" alpha beta)" = "$(printf '2\nalpha\nbeta')" ] ;;
        12_stdin) [ "$(printf 'hello world\nsecond line\n' | "$tmp/ex_$stem")" = "$(printf '2\n4')" ] ;;
        *)        "$tmp/ex_$stem" >/dev/null ;;
    esac
done
cat >"$tmp/adv_native.void" <<'VOID'
struct Quad { a: int, b: int, c: int, d: int }
fn make_quad(x: int) -> Quad { return Quad { a: x, b: x + 1, c: x + 2, d: x + 3 } }
fn sum_quad(q: Quad) -> int { return q.a + q.b + q.c + q.d }
fn make_adder(n: int) -> fn(int) -> int { return fn(x: int) -> int { return x + n } }
q: Quad = make_quad(10)
print(sum_quad(q))
add5: fn(int) -> int = make_adder(5)
print(add5(37))
m: {string: int} = map()
m["alpha"] = 100
m["beta"] = 200
print(m["alpha"] + m["beta"])
VOID
scripts/voidc build "$tmp/adv_native.void" -o "$tmp/adv_native_bin" >/dev/null
[ "$("$tmp/adv_native_bin")" = "$(printf '46\n42\n300')" ]
echo "native host ($(uname -m)) 13 examples + closures + string-map + large-struct verified"

bash scripts/check_native_boundary.sh
