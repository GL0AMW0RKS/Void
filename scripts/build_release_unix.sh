#!/usr/bin/env bash
# Build release artifacts on an Apple Silicon macOS host.
set -euo pipefail
export COPYFILE_DISABLE=1
cd "$(dirname "$0")/.."
out=${1:-"$PWD/release-assets"}
mkdir -p "$out"
out=$(cd "$out" && pwd)
bash scripts/build_unix.sh
bash scripts/build_lower.sh
bash scripts/build_runtime.sh
bash scripts/build_lower_arm64.sh
bash scripts/build_native_linker.sh
bash scripts/build_arm64_state_frontend.sh
bash scripts/build_state_vsi_host.sh
bash scripts/build_state_native_runtime.sh
bash scripts/build_linux_arm64_host.sh
scripts/voidc build --allow-infer compiler/x64/native_x64.void -o build/native/void-x64
scripts/voidc build --allow-infer compiler/win32/main.void -o build/native/void-win32
build/native/void-win32 bootstrap build/native/voidc-x86.exe
scripts/voidc version
scripts/voidc run examples/01_hello.void
bash scripts/build_installers.sh "$out"
cp void-1.1.1.tar.gz void-1.1.1.zip "$out/"
