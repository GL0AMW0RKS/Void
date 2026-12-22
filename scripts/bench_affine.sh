#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
case "$(uname -s)" in
    Darwin) target=macho; flags=(-arch x86_64); compiler=build/native/voidc-macos;;
    Linux) target=elf; flags=(-m64); compiler=build/native/voidc-linux;;
    *) exit 2;;
esac
case "${1:-}" in
    --require-10x|"") ;;
    *) echo "usage: $0 [--require-10x]" >&2; exit 2;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$compiler" examples/mixed/affine.void "$tmp/affine.$target.o"
"${CXX:-c++}" "${flags[@]}" -Wall -Wextra -O3 -std=c++17 tools/state_bench/affine.cpp "$tmp/affine.$target.o" -o "$tmp/bench"
"$tmp/bench" "$@"
