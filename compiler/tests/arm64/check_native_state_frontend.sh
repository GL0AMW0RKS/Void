#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
    strict_native=1
    native_a64() { scripts/voidc build --arch=arm64 "$1" -o "$2"; }
    run_a64() { "$1"; }
    object_a64() { scripts/voidc build --arch=arm64 --emit=object "$1" -o "$2"; }
    link_a64() { clang -arch arm64 "$@"; }
    link_x64() { clang -arch x86_64 "$@"; }
elif [[ $(uname -s) == Linux && $(uname -m) == x86_64 ]] &&
     command -v aarch64-linux-gnu-gcc >/dev/null && command -v qemu-aarch64 >/dev/null; then
    # Cross-host test uses the x86 VSI emitter to generate real AArch64 machine code.
    strict_native=0
    native_a64() {
        rm -f "$tmp/a64.o" "$tmp/state-driver.c" "$2" || return 1
        local table
        table=$(sed -n 's/^[[:space:]]*state[[:space:]][[:space:]]*\([A-Za-z_][A-Za-z_0-9]*\)[[:space:]]*(.*/\1/p' "$1" | head -1) || return 1
        [[ -n $table ]] || return 1
        scripts/voidc build --target=linux --arch=arm64 --emit=object "$1" -o "$tmp/a64.o" || return 1
        printf 'extern int void_run_%s(int); int main(void) { return void_run_%s(1); }\n' "$table" "$table" >"$tmp/state-driver.c" || return 1
        aarch64-linux-gnu-gcc "$tmp/state-driver.c" "$tmp/a64.o" -o "$2" || return 1
    }
    run_a64() { qemu-aarch64 -L /usr/aarch64-linux-gnu "$1"; }
    object_a64() { scripts/voidc build --target=linux --arch=arm64 --emit=object "$1" -o "$2"; }
    link_a64() { aarch64-linux-gnu-gcc "$@"; }
    link_x64() { cc -m64 "$@"; }
else
    echo 'SKIP: native Apple Silicon or x86 Linux cross tools required'
    exit 0
fi
compare() {
    scripts/voidc build --arch=x86_64 "$1" -o "$tmp/x64"
    native_a64 "$1" "$tmp/a64"
    "$tmp/x64" >"$tmp/x64.out"
    run_a64 "$tmp/a64" >"$tmp/a64.out"
    cmp "$tmp/x64.out" "$tmp/a64.out"
    echo "PASS: native Void/NASM frontend / x86 differential $(basename "$1")"
}
# Explicit main entry must work through the actual native State pipeline,
# including the process/standalone object return value.
cat >"$tmp/main-entry.void" <<'EOF'
state players(group, id, score, delta)
query top3 = max(score) by group[3] tie id
fn main() -> int {
    put players[0] = (0, 0, 100, 0)
    print(top3(0))
    return 7
}
EOF
VOID_STATE_MACHINE_IR=1 VOID_ZERO_LEGACY=$strict_native native_a64 "$tmp/main-entry.void" "$tmp/a64"
rc=0
run_a64 "$tmp/a64" >"$tmp/main-entry.out" || rc=$?
[[ $rc == 7 ]]
printf '0\n' >"$tmp/main-entry.expected"
cmp "$tmp/main-entry.expected" "$tmp/main-entry.out"
VOID_STATE_MACHINE_IR=1 VOID_ZERO_LEGACY=$strict_native object_a64 "$tmp/main-entry.void" "$tmp/main-entry.o"
printf 'extern int void_run_players(int); int main(void) { return void_run_players(1); }\n' >"$tmp/main-entry.c"
link_a64 "$tmp/main-entry.c" "$tmp/main-entry.o" -o "$tmp/main-entry-link"
rc=0
run_a64 "$tmp/main-entry-link" >"$tmp/main-entry-link.out" || rc=$?
[[ $rc == 7 ]]
cmp "$tmp/main-entry.expected" "$tmp/main-entry-link.out"
echo "PASS: native State explicit main, return value, and relocatable object ABI"
compare compiler/state/examples/ratings.void
compare compiler/state/examples/stock.void
cat >"$tmp/subset.void" <<'EOF'
state rows(g,id,v,d)
query best = min(v) by g[2] tie id
put rows[0] = (0,0,40,3)
put rows[1] = (0,1,30,1)
put rows[2] = (1,2,10,2)
each rows.v += d
print(best(0))
rows[1].v = 50
print(best(0))
delete rows[0]
print(best(0))
dump rows
EOF
compare "$tmp/subset.void"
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
# High lexical slot count does not consume one VSI virtual register per slot.
{
    echo 'state rows(g,id,v)'
    echo 'query best = min(v) by g[1] tie id'
    for ((i=0;i<100;i++)); do printf 'let v%s = %s\n' "$i" "$i"; done
    echo 'print(v99+v0)'
} >"$tmp/slots.void"
VOID_STATE_MACHINE_IR=1 compare "$tmp/slots.void"
build/native/void-state-arm64 ir <"$tmp/slots.void" >"$tmp/slots.S" 3>"$tmp/slots.vsi"
read -r vcount <<<"$(od -An -tu8 -j16 -N8 "$tmp/slots.vsi")"
(( vcount < 64 )) || { echo 'FAIL: source IR did not compact temporary vregs'; exit 1; }
echo "PASS: 100 lexical slots reuse $vcount VSI vregs"
# Generated source exceeds the original 64-block CFG ceiling while retaining
# low virtual-register pressure; force actual machine lowering, never fallback.
{
    echo 'state rows(g,id,v)'
    echo 'query best = min(v) by g[1] tie id'
    echo 'let sum = 0'
    for ((i=0;i<20;i++)); do
        echo 'for j in 0..3 { sum = sum+j print(sum) }'
    done
} >"$tmp/many_cfg.void"
VOID_STATE_MACHINE_IR=1 compare "$tmp/many_cfg.void"
build/native/void-state-arm64 ir <"$tmp/many_cfg.void" >"$tmp/many_cfg.S" 3>"$tmp/many_cfg.vsi"
read -r bcount <<<"$(od -An -tu8 -j24 -N8 "$tmp/many_cfg.vsi")"
(( bcount > 64 )) || { echo 'FAIL: generated source did not exceed 64 CFG blocks'; exit 1; }
echo "PASS: $bcount CFG blocks lower to forced machine code"
# The native ARM64 frontend now has a dynamically grown record buffer and
# accepts CFGs beyond the old 256-block limit. The NASM bootstrap on Linux
# x86-64 still has the old limit; retain its explicit capacity test there.
{
    echo 'state rows(g,id,v)'
    echo 'query best = min(v) by g[1] tie id'
    for ((i=0;i<270;i++)); do echo 'print(1)'; done
} >"$tmp/capacity.void"
if [[ $(uname -s) == Darwin && $(uname -m) == arm64 ]]; then
    build/native/void-state-arm64 ir <"$tmp/capacity.void" >"$tmp/capacity.S" 3>"$tmp/capacity.vsi"
    read -r bcount <<<"$(od -An -tu8 -j24 -N8 "$tmp/capacity.vsi")"
    (( bcount > 256 )) || { echo 'FAIL: generated source did not exceed 256 CFG blocks'; exit 1; }
    VOID_STATE_MACHINE_IR=1 VOID_STATE_TRACE_BACKEND=1 compare "$tmp/capacity.void"
    for ((i=0;i<270;i++)); do echo 1; done >"$tmp/capacity.expected"
    cmp "$tmp/a64.out" "$tmp/capacity.expected"
    echo "PASS: $bcount CFG blocks execute in native ARM64 VSI machine code"
else
    rm -f "$tmp/capacity-a64"
    if VOID_STATE_MACHINE_IR=1 native_a64 "$tmp/capacity.void" "$tmp/capacity-a64"; then
        echo 'FAIL: oversized CFG accepted by fixed-capacity x86 bootstrap'; exit 1
    fi
    [[ ! -e "$tmp/capacity-a64" ]]
    VOID_STATE_MACHINE_IR=auto compare "$tmp/capacity.void"
    echo 'PASS: x86 bootstrap VSI capacity rejection and verified auto fallback'
fi
cat >"$tmp/modzero.void" <<'EOF'
state rows(g,id,v)
query best = min(v) by g[1] tie id
print(7 % 0)
EOF
native_a64 "$tmp/modzero.void" "$tmp/a64"
if run_a64 "$tmp/a64"; then echo 'FAIL: modulo zero did not fail'; exit 1; fi
cat >"$tmp/drift.void" <<'EOF'
state rows(g,id,v,d)
query best = min(v) by g[1] tie id
put rows[0] = (0,0,4294967292,3)
put rows[1] = (0,1,5,2)
for i in 0..7 { each rows.v += d }
print(best(0))
for i in 7..0 { each rows.v += d }
for i in 0..33 { each rows.d += d }
dump rows
EOF
compare "$tmp/drift.void"
build/native/void-state-arm64 <"$tmp/drift.void" >"$tmp/drift.S"
grep -q 'bl FN(void_a64_state_drift)' "$tmp/drift.S"
grep -q 'bl FN(void_a64_state_try_virtualize)' "$tmp/drift.S"
echo 'PASS: guarded fused drift lowering'
cat >"$tmp/scatter.void" <<'EOF'
state rows(g,id,v)
query best = min(v) by g[2] tie id
seed 123
for i in 0..8 { put rows[i] = (i % 2,i,i+2) }
for i in 0..100 { rows[rand() % 8].v = rand() % 1024 }
print(best(0))
print(best(1))
dump rows
EOF
compare "$tmp/scatter.void"
build/native/void-state-arm64 <"$tmp/scatter.void" >"$tmp/scatter.S"
grep -q 'bl FN(void_a64_state_scatter)' "$tmp/scatter.S"
echo 'PASS: checked scatter lowering'
cat >"$tmp/unsupported.void" <<'EOF'
state rows(g,id,v)
query best = min(v) by g[1] tie id
print(input())
EOF
if native_a64 "$tmp/unsupported.void" "$tmp/a64"; then echo 'FAIL: unsupported for accepted'; exit 1; fi
echo 'PASS: input() executable rejection'
if [[ ${VOID_ARM64_FULL_DIFF:-0} == 1 ]]; then
    for name in queue pools permuted irregular shapes phases world; do
        compare "compiler/state/examples/$name.void"
    done
fi
# Fold is selected only for complete reduction-only visibility programs.
build/native/void-state-arm64 object < compiler/state/examples/visibility.void >"$tmp/fold.S"
grep -q 'bl FN(void_a64_state_fold)' "$tmp/fold.S"
{ cat compiler/state/examples/visibility.void; echo 'dump fragments'; } >"$tmp/fold-near-miss.void"
build/native/void-state-arm64 object <"$tmp/fold-near-miss.void" >"$tmp/fold-near-miss.S"
if grep -q 'bl FN(void_a64_state_fold)' "$tmp/fold-near-miss.S"; then
    echo 'FAIL: observer-bearing state program selected fold'; exit 1
fi
echo 'PASS: guarded reduction-only fold lowering'
# Link two independent state objects, test reentrant calls and borrowed scratch.
# The visibility input covers repeated group keys, randomized tie order and
# unconsumed input words. Failure calls use /dev/null to avoid mixing output.
cat >"$tmp/stream.void" <<'EOF'
state streamrows(g,id,v)
query best = min(v) by g[1] tie id
for i in 0..4 { put streamrows[i] = (0,i,i+50) }
for i in 0..input() { streamrows[input()].v = input() }
print(best(0))
dump streamrows
EOF
build/native/void-state-arm64 object <"$tmp/stream.void" >"$tmp/stream.S"
grep -q 'bl FN(void_a64_state_stream)' "$tmp/stream.S"
cat >"$tmp/feed.c" <<'EOF'
#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <fcntl.h>
#include <unistd.h>
#include <assert.h>
extern int void_feed_fragments(int,const uint32_t *,size_t);
extern size_t void_bytes_fragments(void);
extern int void_work_fragments(int,const uint32_t *,size_t,void*,size_t);
extern int void_run_foods(int);
extern int void_feed_streamrows(int,const uint32_t*,size_t);
extern size_t void_bytes_foods(void);
extern int void_work_foods(int,const uint32_t*,size_t,void*,size_t);
int main(void) {
    uint32_t words[]={5,0,40,9,0,20,4,1,100,2,0,20,3,1,30,7,999};
    size_t bytes=void_bytes_fragments();
    void *scratch=malloc(bytes);
    assert(scratch);
    int sink=open("/dev/null",O_WRONLY);
    assert(sink>=0);
    assert(void_feed_fragments(sink,NULL,1)==1);
    assert(void_feed_fragments(sink,words,3)==1);
    uint32_t badgroup[]={1,2048,5,0};
    uint32_t badtie[]={1,0,5,UINT32_MAX};
    uint32_t toolarge[]={131073};
    uint32_t empty[]={0};
    assert(void_feed_fragments(sink,badgroup,4)==1);
    assert(void_feed_fragments(sink,badtie,4)==1);
    assert(void_feed_fragments(sink,toolarge,1)==1);
    assert(void_feed_fragments(1,empty,1)==0);
    assert(void_work_fragments(sink,words,17,scratch,bytes-1)==1);
    assert(void_work_fragments(sink,words,3,scratch,bytes)==1);
    assert(void_feed_fragments(1,words,17)==0);
    assert(void_work_fragments(1,words,17,scratch,bytes)==0);
    assert(void_run_foods(1)==0);
    uint32_t pairs[]={3,0,5,1,10,0,11,900};
    assert(void_feed_streamrows(sink,pairs,3)==1);
    uint32_t zero[]={0};
    assert(void_feed_streamrows(1,zero,1)==0);
    assert(void_feed_streamrows(1,pairs,8)==0);
    size_t fbytes=void_bytes_foods();
    void *fscratch=malloc(fbytes);
    assert(fscratch);
    assert(void_work_foods(1,NULL,0,fscratch,fbytes)==0);
    free(fscratch);
    free(scratch);
    close(sink);
    return 0;
}
EOF
scripts/voidc build --arch=x86_64 --emit=object compiler/state/examples/visibility.void -o "$tmp/xfeed.o"
scripts/voidc build --arch=x86_64 --emit=object compiler/state/examples/ratings.void -o "$tmp/xratings.o"
scripts/voidc build --arch=x86_64 --emit=object "$tmp/stream.void" -o "$tmp/xstream.o"
object_a64 "$tmp/stream.void" "$tmp/astream.o"
object_a64 compiler/state/examples/visibility.void "$tmp/afeed.o"
object_a64 compiler/state/examples/ratings.void "$tmp/aratings.o"
link_x64 "$tmp/feed.c" "$tmp/xfeed.o" "$tmp/xratings.o" "$tmp/xstream.o" -o "$tmp/xfeed"
link_a64 "$tmp/feed.c" "$tmp/afeed.o" "$tmp/aratings.o" "$tmp/astream.o" -o "$tmp/afeed"
"$tmp/xfeed" >"$tmp/xfeed.out"
run_a64 "$tmp/afeed" >"$tmp/afeed.out"
cmp "$tmp/xfeed.out" "$tmp/afeed.out"
echo 'PASS: native reentrant feed/run/workspace ABI, two objects, invalid input and differential output'
