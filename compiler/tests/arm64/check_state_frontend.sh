#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
    native_a64() { VOID_EXPERIMENTAL_ARM64_STATE=1 scripts/voidc build --arch=arm64 "$1" -o "$2"; }
    run_a64() { "$1"; }
elif [[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] &&
     command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    native_a64() {
        rm -f "$tmp/a64.o" "$2" || return 1
        VOID_EXPERIMENTAL_ARM64_STATE=1 scripts/voidc build --target=linux --arch=arm64 --emit=object "$1" -o "$tmp/a64.o" || return 1
        aarch64-linux-gnu-gcc "$tmp/a64.o" -o "$2" || return 1
    }
    run_a64() { qemu-aarch64 -L /usr/aarch64-linux-gnu "$1"; }
else
    echo 'SKIP: native Apple Silicon or x86 Linux cross linker and qemu-aarch64 required'
    exit 0
fi
compare() {
    scripts/voidc build --arch=x86_64 "$1" -o "$tmp/x64"
    native_a64 "$1" "$tmp/a64"
    "$tmp/x64" >"$tmp/x64.out"
    run_a64 "$tmp/a64" >"$tmp/a64.out"
    cmp "$tmp/x64.out" "$tmp/a64.out"
    echo "PASS: x86-64 / ARM64 $(basename "$1") output"
}
compare compiler/state/examples/ratings.void
compare compiler/state/examples/stock.void
cat >"$tmp/smoke.void" <<'EOF'
state rows(g,id,v,d)
query best = min(v) by g[2] tie id
seed 123
for i in 0..7 {
    put rows[i] = (i % 2,i,rand() % 100,3)
}
let n = 0
for k in 0..3 {
    each rows.v += d
    print(best(n % 2))
    n = n + 1
}
rows[1].v = 0
print(best(1))
delete rows[1]
batch 2 print(best(1))
dump rows
EOF
compare "$tmp/smoke.void"
cat >"$tmp/random.void" <<'EOF'
state rows(g,id,v)
query best = max(v) by g[1] tie id
for i in 0..777 {
    put rows[i] = (0,i,rand())
}
for i in 0..19 {
    print(best(0))
    rows[best(0)].v = rand() % 1000
}
dump rows
EOF
compare "$tmp/random.void"
cat >"$tmp/modzero.void" <<'EOF'
state rows(g,id,v)
query best = min(v) by g[1] tie id
print(7 % 0)
EOF
native_a64 "$tmp/modzero.void" "$tmp/a64"
if run_a64 "$tmp/a64"; then echo 'FAIL: modulo zero did not fail'; exit 1; fi
cat >"$tmp/invalid.void" <<'EOF'
state rows(g,id,v)
query best = min(v) by g[1] tie id
print(input())
EOF
if native_a64 "$tmp/invalid.void" "$tmp/a64"; then echo 'FAIL: unsupported input() accepted'; exit 1; fi
echo 'PASS: runtime failure and explicit unsupported-input rejection'
