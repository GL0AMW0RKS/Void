#!/usr/bin/env bash
# Precompile the four Unix runtime variants for this host's object format.
set -eo pipefail
cd "$(dirname "$0")/.."
root=$PWD
mkdir -p build/native
tmp=$(mktemp -d build/native/.runtime.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
host=$(uname -s)
cpu=$(uname -m)
if (( $# == 0 )); then set -- arm64 x86_64; fi
for arch in "$@"; do
        case $host in
            Darwin) cc=(${CC:-cc} -arch "$arch"); linker=(ld -r -arch "$arch");;
            Linux)
                if [[ $arch == arm64 && $cpu != aarch64 ]]; then
                    cc=(clang --target=aarch64-linux-gnu); linker=(aarch64-linux-gnu-ld -r)
                elif [[ $arch == x86_64 && $cpu != x86_64 ]]; then
                    cc=(clang --target=x86_64-linux-gnu); linker=(x86_64-linux-gnu-ld -r)
                else
                    cc=(${CC:-cc}); linker=(ld -r)
                fi;;
        esac
        scripts/voidc build --arch="$arch" --emit=object compiler/unix/runtime.void -o "$root/$tmp/runtime-$arch.o"
        for suffix in '' -threads; do
            define=()
            [[ -z $suffix ]] || define=(-DVOID_THREADS)
            "${cc[@]}" "${define[@]}" -c compiler/unix/syscalls.S -o "$tmp/syscalls-$arch$suffix.o"
            "${linker[@]}" "$tmp/runtime-$arch.o" "$tmp/syscalls-$arch$suffix.o" -o "$tmp/combined-$arch$suffix.o"
            mv "$tmp/combined-$arch$suffix.o" "build/native/runtime-$arch$suffix.o"
        done
done
