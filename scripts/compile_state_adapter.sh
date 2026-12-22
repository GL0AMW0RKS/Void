#!/usr/bin/env bash
# Generate foreign benchmark adapters. No compiler front end in this script.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
if [[ $# -ne 2 && ( $# -ne 4 || $3 != --target ) ]]; then
    echo 'usage: compile_state_adapter.sh source.vstate directory [--target win64|darwin-arm64]' >&2
    exit 2
fi
case ${4:-darwin-arm64} in
    darwin-arm64) mode=a; ext=s;;
    win64) mode=s; ext=asm;;
    *) echo "unknown target: $4" >&2; exit 2;;
esac
tool=$root/build/native/void-plan
if [[ ! -x $tool ]] || [[ -n $(find "$root/tools/state_bench/abi" -type f -newer "$tool" -print -quit) ]]; then
    bash "$root/scripts/build_state_adapter.sh"
fi
mkdir -p "$2"
tmp=$(mktemp -d "$2/.plan.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
if ! "$tool" "$mode" < "$1" > "$tmp/plan.$ext" || ! "$tool" h < "$1" > "$tmp/plan.hpp"; then
    echo "invalid state declaration or I/O error: $1" >&2
    exit 2
fi
mv "$tmp/plan.$ext" "$tmp/plan.hpp" "$2/"
