#!/bin/sh
set -eu
cd "$(dirname "$0")"
if [ "$(uname -sm)" != "Darwin arm64" ]; then
    echo 'Generated assembly currently requires Darwin arm64' >&2
    exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for spec in units ratings; do
    bash ../../scripts/compile_state_adapter.sh "$spec.vstate" "$tmp/$spec"
done
cxx=${CXX:-c++}
"$cxx" -std=c++17 -O3 -pthread -I"$tmp/ratings" ratings.cpp "$tmp/ratings/plan.s" -o "$tmp/ratings-test"
"$tmp/ratings-test"
"$cxx" -std=c++17 -O3 -pthread -DGENERATED_PLAN -I"$tmp/units" bench.cpp "$tmp/units/plan.s" -o "$tmp/bench"
"$tmp/bench" "$@"
