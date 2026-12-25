#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
 Darwin) compiler=build/native/voidc-macos; suffix=macho; flags=(-arch x86_64); nasmflags=(-f macho64 --prefix _ -DVOID_DARWIN=1);;
 Linux) compiler=build/native/voidc-linux; suffix=elf; flags=(-m64); nasmflags=(-f elf64);;
 *) exit 2;;
esac
mkdir -p build/native
tmp=$(mktemp -d build/native/.state-front.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
[[ -x "$compiler" ]] || bash scripts/build_unix.sh
"$compiler" compiler/state/arm64/state_frontend.void "$tmp/front.$suffix.o"
[[ -s "$tmp/front.$suffix.o" ]] || { echo "State bootstrap compiler did not produce a frontend object" >&2; exit 1; }
"${NASM:-nasm}" "${nasmflags[@]}" compiler/state/arm64/state_frontend_io.asm -o "$tmp/io.o"
"${CC:-cc}" "${flags[@]}" "$tmp/io.o" "$tmp/front.$suffix.o" -o "$tmp/front"
[[ -s "$tmp/front" && -x "$tmp/front" ]] || { echo "State frontend executable missing" >&2; exit 1; }
if [[ $suffix == macho && $(uname -m) == arm64 ]]; then
    [[ -f build/native/runtime-arm64.o ]] || bash scripts/build_runtime.sh arm64
    VOID_BOOTSTRAP_HOST=1 VOID_SYSTEM_LINK=1 scripts/voidc build --arch=arm64 --emit=object \
        compiler/state/arm64/state_frontend.void -o "$PWD/$tmp/front-arm64.o"
    "${CC:-cc}" -arch arm64 -c compiler/state/arm64/state_frontend_io_arm64.S -o "$tmp/io-arm64.o"
    "${CC:-cc}" -arch arm64 "$tmp/io-arm64.o" "$tmp/front-arm64.o" build/native/runtime-arm64.o -o "$tmp/front-arm64"
    lipo -create "$tmp/front" "$tmp/front-arm64" -output build/native/void-state-arm64
    codesign --force --sign - build/native/void-state-arm64
else
    mv -f "$tmp/front" build/native/void-state-arm64
fi
