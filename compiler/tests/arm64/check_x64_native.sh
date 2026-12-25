#!/usr/bin/env bash
# Direct Mach-O x64 regression, run on Apple Silicon with Rosetta available.
set -euo pipefail
cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
build() {
    VOID_ZERO_LEGACY=1 CC=/nonexistent NASM=/nonexistent VOID_NATIVE_LINK_TRACE=1 scripts/voidc build --arch=x86_64 "$1" -o "$2"
}
for name in map_strings 104_type_alias fixed_integers; do
    fixture="compiler/tests/e2e/$name"
    build "$fixture.void" "$tmp/$name"
    "$tmp/$name" | cmp - "$fixture.expected"
done
for name in u0_target_model u4_regalloc_targets u6_abi_matrix; do
    fixture="compiler/tests/arm64/$name.void"
    build "$fixture" "$tmp/$name-x86_64"
    scripts/voidc build --arch=arm64 "$fixture" -o "$tmp/$name-arm64"
    "$tmp/$name-x86_64" > "$tmp/x64"
    "$tmp/$name-arm64" | cmp - "$tmp/x64"
done
for name in sum_serial sum_parallel; do
    build "bench/cases/$name.void" "$tmp/$name"
    [[ $("$tmp/$name") == 202067755460992 ]]
done
build bench/cases/spawn_latency_1k.void "$tmp/spawn_latency_1k"
[[ $("$tmp/spawn_latency_1k") == 0 ]]
echo 'PASS: x64 native Mach-O ABI, symbol/runtime linking and threaded workloads'
