#!/usr/bin/env bash
# Build the State source object on the x86 bootstrap, run on an ARM64
# Linux runner, compare complete stdout to the x86-64 reference.
set -euo pipefail
cd "$(dirname "$0")/../../.."
[[ $# == 2 ]] || { echo "usage: $0 emit|run|run-qemu artifact-dir" >&2; exit 2; }
mode=$1; dir=$2
harness=compiler/tests/arm64/cross_state_harness.c
case "$mode" in
 emit)
    mkdir -p "$dir"
    tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
    scripts/voidc build --arch=x86_64 --emit=object compiler/state/examples/ratings.void -o "$tmp/ratings.o"
    scripts/voidc build --arch=x86_64 --emit=object compiler/state/examples/visibility.void -o "$tmp/visibility.o"
    if [[ $(uname -s) == Darwin ]]; then hostflags=(-arch x86_64); else hostflags=(-m64); fi
    cc "${hostflags[@]}" "$harness" "$tmp/ratings.o" "$tmp/visibility.o" -o "$tmp/reference"
    "$tmp/reference" > "$dir/state.expected"
    python3 - "$dir/state.expected" <<'PY'
import sys
values=list(map(int,open(sys.argv[1]).read().splitlines()))
assert len(values)==2054, len(values)
expected=[0xffffffff]*2048
expected[0]=11
expected[7]=3
expected[2047]=17
assert values[:2048]==expected and values[2048:]==[1,4,5,4,2,5]
PY
    VOID_STATE_MACHINE_IR=1 scripts/voidc build --target=linux --arch=arm64 --emit=object compiler/state/examples/ratings.void -o "$dir/state_ratings.o"
    # Visibility exercises the reduction-only fold and native feed path.
    scripts/voidc build --target=linux --arch=arm64 --emit=object compiler/state/examples/visibility.void -o "$dir/state_visibility.o"
    echo 'PASS cross-compiled ARM64 State artifact generation and x86 output oracle'
    ;;
 run|run-qemu)
    tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
    if [[ "$mode" == run ]]; then
        [[ $(uname -s) == Linux && ( $(uname -m) == arm64 || $(uname -m) == aarch64 ) ]]
        cc "$harness" "$dir/state_ratings.o" "$dir/state_visibility.o" -o "$tmp/arm"
        "$tmp/arm" > "$tmp/actual"
    else
        aarch64-linux-gnu-gcc -static "$harness" "$dir/state_ratings.o" "$dir/state_visibility.o" -o "$tmp/arm"
        qemu-aarch64 "$tmp/arm" > "$tmp/actual"
    fi
    cmp "$dir/state.expected" "$tmp/actual"
    echo "PASS $mode ARM64 CLI source artifact and full State feed output"
    ;;
 *) exit 2;;
esac
