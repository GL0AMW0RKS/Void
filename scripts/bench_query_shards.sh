#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"${CXX:-c++}" -O3 -std=c++17 -pthread -c tools/state_bench/query_shards.cpp -o "$tmp/ref.o"
CXX="${CXX:-c++}" CC="${CXX:-c++}" scripts/voidc build examples/mixed/query_shards.void "$tmp/ref.o" -o "$tmp/query" 2>"$tmp/link" || {
    cat "$tmp/link" >&2
    exit 1
}
"$tmp/query"
