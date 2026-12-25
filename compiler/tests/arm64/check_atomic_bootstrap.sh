#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
case "$(uname -s)/$(uname -m)" in
 Darwin/arm64|Darwin/x86_64) host=macos; fmt=macho;;
 Linux/x86_64) host=linux; fmt=elf;;
 *) echo 'SKIP: x86 bootstrap host unavailable'; exit 0;;
esac
tmp=$(mktemp -d)
a=; b=
cleanup() {
    [[ -z "$a" ]] || wait "$a" 2>/dev/null || true
    [[ -z "$b" ]] || wait "$b" 2>/dev/null || true
    rm -rf "$tmp"
}
trap cleanup EXIT
bash scripts/build_unix.sh
bash scripts/build_unix.sh & a=$!
bash scripts/build_unix.sh & b=$!
for i in 1 2 3; do
    "build/native/voidc-$host" compiler/state/examples/ratings.void "$tmp/p$i.$fmt" >/dev/null
    [[ -s "$tmp/p$i.$fmt" ]]
    [[ $("$tmp/p$i.$fmt") == $'1\n4\n5\n4\n2\n5' ]]
done
wait "$a"; a=
wait "$b"; b=
echo 'PASS concurrent bootstrap rebuilds with valid compiler consumers'
