#!/usr/bin/env bash
# Assemble the Void compiler for win64 with nasm.
#
# Only the translation units that the compiler is linked from are assembled;
# compiler/common/project_loader.asm and friends are %included by their users and
# must not be assembled on their own.
#
#   NASM=/path/to/nasm ./scripts/assemble_win64.sh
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
OUT="${OBJ_DIR:-build/obj}"
mkdir -p "$OUT"

SOURCES=(
    compiler/main.asm
    compiler/parser.asm
    compiler/codegen.asm
    compiler/pe.asm
    compiler/common/fileio.asm
)

for src in "${SOURCES[@]}"; do
    obj="$OUT/$(basename "${src%.asm}").obj"
    printf '%-28s -> %s\n' "$src" "$obj"
    "$NASM" -f win64 "$src" -o "$obj"
done

echo "done; link with link.exe (subsystem:console, entry:_start) as scripts/build_simple.bat does"
