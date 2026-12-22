#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
case "$(uname -s)" in
    Darwin) target=macho; flags=(-arch x86_64); host=(-DVOID_DARWIN=1);;
    Linux) target=elf; flags=(-m64); host=(-DVOID_LINUX=1);;
    *) exit 2;;
esac
modes=(default no_table no_seed no_groups no_prefix no_cache)
case "${1:-}" in
    --require-10x) modes=(default);;
    "") ;;
    *) echo "usage: $0 [--require-10x]" >&2; exit 2;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for mode in "${modes[@]}"; do
    args=("${host[@]}")
    case "$mode" in
        no_table) args+=(-DVOID_DISABLE_TABLE=1);;
        no_seed) args+=(-DVOID_DISABLE_SEED=1);;
        no_groups) args+=(-DVOID_DISABLE_GROUPS=1);;
        no_prefix) args+=(-DVOID_DISABLE_PREFIX=1);;
        no_cache) args+=(-DVOID_DISABLE_LOOP_CACHE=1);;
    esac
    echo "$mode"
    "${NASM:-nasm}" -w-pp-macro-redef-multi -f bin "${args[@]}" compiler/unix/host.asm -o "$tmp/voidc"
    chmod +x "$tmp/voidc"
    "$tmp/voidc" examples/mixed/incremental.void "$tmp/incremental.$target.o"
    "${CXX:-c++}" "${flags[@]}" -O3 -std=c++17 tools/state_bench/incremental.cpp "$tmp/incremental.$target.o" -o "$tmp/bench"
    if [[ $mode == default ]]; then "$tmp/bench" mixed "$@"; else "$tmp/bench"; fi
done
