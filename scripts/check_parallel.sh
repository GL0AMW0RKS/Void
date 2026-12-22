#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
case $(uname) in
    Darwin) arches=(arm64 x86_64); raw=macos; suffix=macho;;
    Linux) arches=(x86_64); raw=linux; suffix=elf;;
esac
cat >"$tmp/fold.void" <<'VOID'
fn mixed(n: int) -> int {
    acc = 123
    for i in 19..n { acc = acc + i / 3 + i % 7 + i / 1 + i % 2147483647 }
    return acc
}
fn fallback(n: int) -> int {
    total = 11
    for i in 2..n { total = total + i / n + i % 2 }
    return total
}
VOID
cat >"$tmp/ref.c" <<'C'
#include <stdint.h>
#include <stdio.h>
extern uint64_t mixed(int64_t),fallback(int64_t);
typedef unsigned __int128 U;
static U t(U x) {return x*(x-1)/2;}
static U f(U n,U d) {return t(n/d)*d+n/d*(n%d);}
static U prefix(U n) {return f(n,3)+3*t(n)-7*f(n,7)-2147483647*f(n,2147483647);}
int main(void) {
    uint64_t sum=123, other=11;
    for(int n=-20;n<10000;n++) {
        if(mixed(n)!=sum || fallback(n)!=other) return 1;
        if(n>=19) sum+=n/3+n%7+n+n%2147483647;
        if(n>=2) other+=n%2;
    }
    uint64_t x=INT64_MAX;
    for(int i=0;i<10000;i++){
        uint64_t want=x<=19?123:123+prefix(x)-prefix(19);
        if(mixed(x)!=want) return 2;
        x=(x*6364136223846793005ULL+1)&INT64_MAX;
    }
    puts("verified 20020 quotient ranges and 10020 fallback ranges");
}
C
printf '0\n0\n20540\n41\n38\n42\n1\n0\n7\n9\n' > "$tmp/ref"
for arch in "${arches[@]}"; do
    flags=()
    if [[ $raw == macos ]]; then flags=(-arch "$arch"); else flags=(-m64); fi
    scripts/voidc build --arch="$arch" examples/mixed/parallel.void -o "$tmp/tasks"
    for round in {1..5}; do "$tmp/tasks" | diff -u "$tmp/ref" -; done
    echo "$arch worker counts, closures, atomic updates and worker memory passed"
    scripts/voidc build --arch="$arch" --emit=object "$tmp/fold.void" -o "$tmp/fold.o"
    cc "${flags[@]}" -O2 "$tmp/ref.c" "$tmp/fold.o" -o "$tmp/qr"
    "$tmp/qr"
done
"build/native/voidc-$raw" "$tmp/fold.void" "$tmp/qr.$suffix.o"
cc "${flags[@]}" -O2 "$tmp/ref.c" "$tmp/qr.$suffix.o" -o "$tmp/qr"
"$tmp/qr"
for triple in aarch64-linux-gnu x86_64-linux-gnu; do
    clang --target="$triple" -DVOID_THREADS -c compiler/unix/syscalls.S -o "$tmp/$triple.o"
done
