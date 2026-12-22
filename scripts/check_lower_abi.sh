#!/usr/bin/env bash
# Exercise the hosted ABI with a real C variadic callee and typed map values.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/void.project.json" <<'JSON'
{"native":{"sources":["main.void","test.c"],"varargs":{"total":1}}}
JSON
cat > "$tmp/main.void" <<'VOID'
extern fn roundtrip(x: i8, y: u16, z: i32) -> i8
extern fn maxword() -> u64
fn echo_byte(n: uint8) -> int8 { return n as int8 }
print(roundtrip(255, 65537, 4294967294))
print(maxword())
extern fn scale(x: float) -> float
extern fn total(n: int, x: float, y: float) -> float
print(scale(1.5))
print(total(2,1.5,2.5))
VOID
cat > "$tmp/test.c" <<'C'
#include <stdarg.h>
#include <stdint.h>
extern int8_t echo_byte(uint8_t);
int8_t roundtrip(int8_t x, uint16_t y, int32_t z) {
    if (x != -1 || y != 1 || z != -2) return 0;
    return echo_byte(128);
}
uint64_t maxword(void) { return UINT64_MAX; }
double scale(double x) { return x * 2; }
double total(long n, ...) {
    va_list args;
    va_start(args, n);
    double sum = 0;
    while (n--) sum += va_arg(args, double);
    va_end(args);
    return sum;
}
C
printf -- '-128\n18446744073709551615\n3.000000\n4.000000\n' > "$tmp/expected"
if (( $# == 0 )); then
    cpu=$(uname -m)
    set -- "${cpu/aarch64/arm64}"
fi
for arch in "$@"; do
    scripts/voidc run --arch "$arch" "$tmp" > "$tmp/actual"
    cmp "$tmp/expected" "$tmp/actual"
    for case_name in map_strings 104_type_alias fixed_integers; do
        fixture=compiler/tests/e2e/$case_name
        scripts/voidc run --arch "$arch" "$fixture.void" > "$tmp/actual"
        cmp "$fixture.expected" "$tmp/actual"
    done
    echo "PASS $arch fixed integers, typed maps, aliases, floating-point and variadic C calls"
done
