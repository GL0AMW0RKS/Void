#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
    Darwin) compiler=build/native/voidc-macos; suffix=macho; format=macho64; flags=(-arch x86_64); nasmflags=(--prefix _ -DVOID_DARWIN=1);;
    Linux) compiler=build/native/voidc-linux; suffix=elf; format=elf64; flags=(-m64); nasmflags=();;
    *) exit 2;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
[[ -x "$compiler" ]] || bash scripts/build_unix.sh
"$compiler" tools/state_bench/abi/plan.void "$tmp/plan.$suffix.o"
"${NASM:-nasm}" -f "$format" "${nasmflags[@]}" tools/state_bench/abi/io.asm -o "$tmp/io.o"
"${CC:-cc}" "${flags[@]}" "$tmp/io.o" "$tmp/plan.$suffix.o" -o "$tmp/plan"
mv "$tmp/plan" build/native/void-plan
