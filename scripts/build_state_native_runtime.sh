#!/usr/bin/env bash
# Precompile the reusable State wrapper/runtime on macOS and for Linux ARM64.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/native
dir=compiler/state/arm64
if [[ $(uname -s) == Darwin ]]; then
    cc -arch arm64 -I "$dir" -c "$dir/state_native_wrapper.S" -o build/native/state-wrapper-macho-arm64.o
    cc -arch arm64 -I "$dir" -c "$dir/state_runtime.S" -o build/native/state-runtime-macho-arm64.o
fi
clang --target=aarch64-linux-gnu -I "$dir" -c "$dir/state_native_wrapper.S" -o build/native/state-wrapper-elf-arm64.o
clang --target=aarch64-linux-gnu -I "$dir" -c "$dir/state_runtime.S" -o build/native/state-runtime-elf-arm64.o
