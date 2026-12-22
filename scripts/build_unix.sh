#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/native
for platform in linux macos; do
    args=(-f bin)
    if [[ $platform == macos ]]; then args+=(-DVOID_DARWIN=1); fi
    "${NASM:-nasm}" -w-pp-macro-redef-multi "${args[@]}" compiler/unix/host.asm -o "build/native/voidc-$platform"
    chmod +x "build/native/voidc-$platform"
done
