#!/usr/bin/env bash
# Run the Void compiler integration suite.
#
# The suite assembles the real parser + code generator into a flat binary, runs it
# under Unicorn with a Linux syscall ABI, then executes the machine code the
# compiler emitted. No Windows host and no MSVC toolchain are required.
#
#   NASM=/path/to/nasm ./scripts/run_e2e_tests.sh [pattern]
#
# Requirements: nasm, python3, `pip install unicorn`.
set -euo pipefail

cd "$(dirname "$0")/.."

find_nasm() {
    if [ -n "${NASM:-}" ] && command -v "$NASM" >/dev/null 2>&1; then
        echo "$NASM"; return 0
    fi
    for candidate in nasm /opt/homebrew/bin/nasm /usr/local/bin/nasm $HOME/.local/bin/nasm /tmp/nasm-install/bin/nasm; do
        if command -v "$candidate" >/dev/null 2>&1; then echo "$candidate"; return 0; fi
    done
    cat >&2 <<'HINT'
nasm not found. Install it (brew install nasm / apt install nasm) or point NASM at it.
To build from source without a package manager:
  curl -sSLO https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/nasm-2.16.03.tar.gz
  tar xzf nasm-2.16.03.tar.gz && cd nasm-2.16.03 && ./configure --prefix=$HOME/.local && make -j8 && make install
  NASM=$HOME/.local/bin/nasm ./scripts/run_e2e_tests.sh
HINT
    return 1
}

NASM="$(find_nasm)" || exit 1
export NASM

python3 -c "import unicorn" 2>/dev/null || {
    echo "missing python package 'unicorn'; run: python3 -m pip install unicorn" >&2
    exit 1
}

exec python3 tools/emu/run_tests.py --nasm "$NASM" "$@"
