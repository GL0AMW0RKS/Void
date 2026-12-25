#!/usr/bin/env bash
# Prelink the AMD64 runtime once, at toolchain build time. User programs are
# encoded and relocated by void-x64, without cc, NASM or ld.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(uname -s) == Darwin ]] || exit 0
mkdir -p build/native
tmp=$(mktemp -d build/native/.x64-native.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
"${CC:-cc}" -arch x86_64 -Wl,-adhoc_codesign tools/voidlink/template_x64.S build/native/runtime-x86_64.o -o "$tmp/template"
"${CC:-cc}" -arch x86_64 -DVOID_TEMPLATE_THREADS -Wl,-adhoc_codesign tools/voidlink/template_x64.S build/native/runtime-x86_64-threads.o -o "$tmp/template-threads"
VOID_BOOTSTRAP_HOST=1 VOID_SYSTEM_LINK=1 scripts/voidc build --allow-infer compiler/x64/native_x64.void -o "$PWD/$tmp/linker"
mv "$tmp/template" build/native/void-template-x64
mv "$tmp/template-threads" build/native/void-template-x64-threads
mv "$tmp/linker" build/native/void-x64
