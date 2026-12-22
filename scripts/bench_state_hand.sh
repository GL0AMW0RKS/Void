#!/usr/bin/env bash
# End-to-end x86-64 state gate. Run every workload even if an earlier
# performance threshold fails. A build or correctness error also fails it.
set -eu
cd "$(dirname "$0")/.."
case "$(uname -s)" in
    Darwin) target=macos; flags=(-arch x86_64);;
    Linux) target=linux; flags=(-m64);;
    *) exit 2;;
esac
rounds=${ROUNDS:-90}
threshold=${MIN_HAND_SPEEDUP:-10}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bash scripts/build_unix.sh
"${CXX:-c++}" "${flags[@]}" -O3 -std=c++17 tools/state_bench/native_reference.cpp -o "$tmp/world"
gate=0
run_workload() {
    local name=$1
    shift
    printf '\n--- %s ---\n' "$name"
    if ! "$@" --rounds "$rounds" --min-hand-speedup "$threshold"; then
        printf 'FAILED %s\n' "$name" >&2
        gate=1
    fi
}
pools=(python3 tools/state_bench/bench_pools.py --hand-only)
run_workload single "${pools[@]}" --single
run_workload pools "${pools[@]}"
run_workload permuted "${pools[@]}" --permuted
run_workload irregular "${pools[@]}" --irregular
run_workload world python3 tools/state_bench/bench_win64.py "build/native/voidc-$target" "$tmp/world" \
    --target "$target" --workload world --hand-only
run_workload phases python3 tools/state_bench/bench_phases.py --compare-tuning
run_workload shapes python3 tools/state_bench/bench_shapes.py --compare-tuning
exit "$gate"
