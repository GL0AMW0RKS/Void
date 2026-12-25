#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/native
# Stage on the destination filesystem: concurrent builds must never expose
# a partially written bootstrap executable to another compiler invocation.
tmp=$(mktemp -d build/native/.bootstrap.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
for platform in linux macos; do
    args=(-f bin)
    if [[ $platform == macos ]]; then args+=(-DVOID_DARWIN=1); fi
    "${NASM:-nasm}" -w-pp-macro-redef-multi "${args[@]}" compiler/unix/host.asm -o "$tmp/voidc-$platform"
    [[ -s "$tmp/voidc-$platform" ]]
    chmod +x "$tmp/voidc-$platform"
done
for platform in linux macos; do
    mv -f "$tmp/voidc-$platform" "build/native/voidc-$platform"
done
