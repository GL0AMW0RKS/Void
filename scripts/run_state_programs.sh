#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
case "$(uname -s)" in
    Darwin) compiler=build/native/voidc-macos; suffix=macho;;
    Linux) compiler=build/native/voidc-linux; suffix=elf;;
    *) exit 2;;
esac
bash scripts/build_unix.sh
for name in ratings stock world; do
    "$compiler" "compiler/state/examples/$name.void" "$tmp/$name.$suffix"
    mv "$tmp/$name.$suffix" "$tmp/$name"
done
"$tmp/ratings" > "$tmp/answers"
printf '1\n4\n5\n4\n2\n5\n' > "$tmp/expected"
diff -u "$tmp/expected" "$tmp/answers"
echo "ratings.void passed"
"$tmp/stock" > "$tmp/answers"
printf '5\n10\n5\n2\n' > "$tmp/expected"
diff -u "$tmp/expected" "$tmp/answers"
echo "stock.void passed"
# Compare all answers and final fields. Timing remains in bench_state_hand.sh.
"$tmp/world" > "$tmp/answers"
"${CXX:-c++}" -std=c++17 -O3 tools/state_bench/native_reference.cpp -o "$tmp/compare"
for plan in scan indexed; do
    "$tmp/compare" "$plan" > "$tmp/expected"
    cmp "$tmp/answers" "$tmp/expected"
done
echo "world.void passed (scan and indexed)"
