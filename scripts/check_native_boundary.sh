#!/usr/bin/env bash
# Exercise the raw Unix runtime via the bootstrap compiler, without Python/C.
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
 Darwin) compiler=build/native/voidc-macos; suffix=macho; flags=(-arch x86_64);;
 Linux) compiler=build/native/voidc-linux; suffix=elf; flags=(-m64);;
 *) exit 2;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if find compiler/state compiler/unix -type f \( -name '*.c' -o -name '*.cpp' -o -name '*.py' -o -name '*.cpp.in' \) | grep .; then
    echo 'foreign compiler/runtime implementation detected' >&2
    exit 1
fi
test ! -e tools/voidc.py
test ! -e scripts/package.py
test ! -e tools/state_bench/compile_state.py
for py in native_bindings native_host polyglot native_asm native_ir verified_plan; do
    test ! -e "tools/$py.py"
done
"$compiler" compiler/unix/runtime.void "$tmp/runtime.$suffix.o"
"$compiler" examples/mixed/native_runtime.void "$tmp/test.$suffix.o"
"${CC:-cc}" "${flags[@]}" -c compiler/unix/syscalls.S -o "$tmp/syscalls.o"
"${CC:-cc}" "${flags[@]}" "$tmp/"*.o -o "$tmp/check"
(cd "$tmp" && ./check > actual)
printf 'hello world\n42\n2.000000\n-23\n' > "$tmp/expected"
cmp "$tmp/actual" "$tmp/expected"
printf 'hello world' | cmp - "$tmp/roundtrip.txt"
bash scripts/build_state_adapter.sh
for n in ratings units external/tweets; do
    input="tools/state_bench/$n.vstate"
    bash scripts/compile_state_adapter.sh "$input" "$tmp/win" --target win64
    bash scripts/compile_state_adapter.sh "$input" "$tmp/mac"
    cmp "$tmp/win/plan.hpp" "$tmp/mac/plan.hpp"
    "${NASM:-nasm}" -f win64 "$tmp/win/plan.asm" -o "$tmp/win/plan.obj"
    if [[ $suffix == macho ]]; then
        "${CC:-cc}" -arch arm64 -c "$tmp/mac/plan.s" -o "$tmp/mac/plan.o"
    fi
done
for bad in 'tick x += y, y += dx' 'tick x += x' 'tick id += dx' 'tick x += dx, x += dy' 'tick missing += dx'; do
    { head -2 tools/state_bench/units.vstate; echo "$bad"; } > "$tmp/bad"
    if build/native/void-plan a < "$tmp/bad" > "$tmp/rejected"; then
        echo "accepted $bad" >&2; exit 1
    fi
    test ! -s "$tmp/rejected"
done
bash scripts/build_lower.sh
"$compiler" examples/bindings/api.void "$tmp/api.vir"
build/native/void-lower q < "$tmp/api.vir" > "$tmp/api.proof"
grep -q '"ops":\["double","double","addx"\],"shorter":43' "$tmp/api.proof"
if build/native/void-lower C missing_fn < "$tmp/api.vir" > "$tmp/rejected"; then
    echo "accepted missing --export" >&2; exit 1
fi
test ! -s "$tmp/rejected"
cat "$tmp/api.vir" "$tmp/api.vir" > "$tmp/dup.vir"
if build/native/void-lower C < "$tmp/dup.vir" > "$tmp/rejected"; then
    echo "accepted duplicate cross-module export" >&2; exit 1
fi
test ! -s "$tmp/rejected"
for badjson in '{"native":{"depends":["a"],"modules":{"a":{"depends":["a"],"sources":["x.void"]}}}}' '{"native":{"depends":["missing"],"modules":{}}}'; do
    if printf '%s' "$badjson" | build/native/void-lower p > "$tmp/rejected"; then
        echo "accepted invalid project manifest: $badjson" >&2; exit 1
    fi
    test ! -s "$tmp/rejected"
done
cat > "$tmp/tier23_stress.void" <<'VOID'
fn region_step(s: string) -> int {
    t: string = s + "!"
    return len(t)
}
fn promote_step(s: string) -> string {
    a: string = s + "_x"
    b: string = a + "_y"
    return b
}
fn caller_step() -> int {
    r: string = promote_step("ok")
    return len(r)
}
acc: int = 0
for i in 0..1000000 {
    acc = acc + region_step("hi")
}
for j in 0..200000 {
    acc = acc + caller_step()
}
for k in 0..1000000 {
    v: vec = vec(8)
    free(v)
}
print(acc)
VOID
test "$(./scripts/voidc run "$tmp/tier23_stress.void")" = "4200000"
echo "native Unix runtime and state adapters passed"
