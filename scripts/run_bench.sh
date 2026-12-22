#!/usr/bin/env bash
# Compare Void against clang -O2 at the instruction level on the same emulated CPU.
#
#   NASM=/path/to/nasm ./scripts/run_bench.sh [--cc clang]
#
# Requirements: nasm, python3, pip install unicorn, clang with the
# x86_64-unknown-linux-gnu target (Apple clang and LLVM both will do).
set -euo pipefail

cd "$(dirname "$0")/.."

find_nasm() {
    if [ -n "${NASM:-}" ] && command -v "$NASM" >/dev/null 2>&1; then echo "$NASM"; return 0; fi
    for candidate in nasm /opt/homebrew/bin/nasm /usr/local/bin/nasm "$HOME/.local/bin/nasm" /tmp/nasm-install/bin/nasm; do
        if command -v "$candidate" >/dev/null 2>&1; then echo "$candidate"; return 0; fi
    done
    echo "nasm not found; set NASM=/path/to/nasm" >&2
    return 1
}

NASM="$(find_nasm)" || exit 1
exec python3 tools/emu/bench.py --nasm "$NASM" "$@"
