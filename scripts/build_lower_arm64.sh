#!/usr/bin/env bash
# Bootstrap the same lower implementation as a native AArch64 executable.
set -eo pipefail
cd "$(dirname "$0")/.."
[[ $(uname) == Darwin && $(uname -m) == arm64 ]] || exit 0
tmp=$(mktemp -d build/native/.native-lower.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
opt=()
[[ ${VOID_HOST_O0:-0} != 1 ]] || opt=(--O0)
objs=()
for src in compiler/unix/lower/{emit,bind,project,quotient,proof}.void compiler/ir/{lower,opt_simd,isel_a64}.void; do
    obj="$PWD/$tmp/$(basename "$src" .void).o"
    # Distinguish compiler/ir/lower.void from any future transport module.
    VOID_BOOTSTRAP_HOST=1 VOID_SYSTEM_LINK=1 scripts/voidc build "${opt[@]+"${opt[@]}"}" --arch=arm64 --emit=object "$src" -o "$obj"
    objs+=("$obj")
done
cc -arch arm64 -c compiler/unix/lower/io_arm64_bits.S -o "$tmp/bits.o"
VOID_BOOTSTRAP_HOST=1 VOID_SYSTEM_LINK=1 scripts/voidc build "${opt[@]+"${opt[@]}"}" --arch=arm64 --emit=object compiler/unix/lower/io_arm64.void -o "$PWD/$tmp/io_arm64.o"
cc -arch arm64 "$tmp/io_arm64.o" "${objs[@]}" "$tmp/bits.o" build/native/runtime-arm64.o -o "$tmp/void-lower-arm64"
mv "$tmp/void-lower-arm64" build/native/void-lower-arm64
# Same lowering objects, but native checked-VIR source parsing feeds the in-memory transport.
sed '/^lower_run()$/d; /^\/\/ @end03$/d' compiler/unix/lower/io_arm64.void > "$tmp/driver.void"
sed '/^\/\/ @void03$/d' compiler/unix/native_parser_arm64.void >> "$tmp/driver.void"
VOID_BOOTSTRAP_HOST=1 VOID_SYSTEM_LINK=1 scripts/voidc build "${opt[@]+"${opt[@]}"}" --arch=arm64 --emit=object "$tmp/driver.void" -o "$PWD/$tmp/driver.o"
link_extra=()
[[ ! -f build/native/voidlink-lib-arm64.o ]] || link_extra=(build/native/voidlink-lib-arm64.o)
cc -arch arm64 "$tmp/driver.o" "${objs[@]}" "${link_extra[@]+"${link_extra[@]}"}" "$tmp/bits.o" build/native/runtime-arm64.o -o "$tmp/voidc-macos-arm64"
mv "$tmp/voidc-macos-arm64" build/native/voidc-macos-arm64
