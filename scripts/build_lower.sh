#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
    Darwin) compiler=build/native/voidc-macos; suffix=macho; flags=(-arch x86_64); nasmflags=(-f macho64 --prefix _);;
    Linux) compiler=build/native/voidc-linux; suffix=elf; flags=(-m64); nasmflags=(-f elf64);;
    *) exit 2;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
[[ -x "$compiler" ]] || bash scripts/build_unix.sh
"$compiler" compiler/unix/lower/emit.void "$tmp/lower.$suffix.o"
"$compiler" compiler/unix/lower/bind.void "$tmp/bind.$suffix.o"
"$compiler" compiler/unix/lower/project.void "$tmp/project.$suffix.o"
"$compiler" compiler/unix/lower/quotient.void "$tmp/quotient.$suffix.o"
"$compiler" compiler/unix/lower/proof.void "$tmp/proof.$suffix.o"
"${NASM:-nasm}" "${nasmflags[@]}" compiler/unix/lower/io.asm -o "$tmp/io.o"
"${CC:-cc}" "${flags[@]}" "$tmp/io.o" "$tmp/lower.$suffix.o" "$tmp/bind.$suffix.o" "$tmp/project.$suffix.o" "$tmp/proof.$suffix.o" "$tmp/quotient.$suffix.o" -o "$tmp/lower"
mv "$tmp/lower" build/native/void-lower
