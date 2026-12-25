#!/usr/bin/env bash
# Emit a standalone AAPCS64 reduction function using the NASM machine-code backend.
set -euo pipefail
if [[ $# != 3 ]]; then
  echo "usage: compile_neon_reduction_arm64.sh sum-u64|min-u32|max-u32 output raw|macho-object|elf-object|macho-asm|elf-asm" >&2
  exit 2
fi
kind=$1
output=$2
format=$3
case "$kind" in sum-u64|min-u32|max-u32);; *) exit 2;; esac
case "$format" in raw|macho-object|elf-object|macho-asm|elf-asm);; *) exit 2;; esac
root=$(cd "$(dirname "$0")/.." && pwd)
case "$output" in /*);; *) output=$PWD/$output;; esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$root"
if [[ $(uname -s) == Darwin ]]; then
  nasm -f macho64 compiler/state/arm64/neon_reduce_host.asm -o "$tmp/host.o"
  clang -arch x86_64 "$tmp/host.o" -o "$tmp/host"
else
  [[ $(uname -m) == x86_64 ]] || { echo "x86-64 build host required" >&2; exit 2; }
  nasm -f elf64 compiler/state/arm64/neon_reduce_host.asm -o "$tmp/host.o"
  cc -no-pie "$tmp/host.o" -o "$tmp/host"
fi
"$tmp/host" "$kind" > "$tmp/raw"
[[ -s "$tmp/raw" ]]
if [[ "$format" == raw ]]; then
  cp "$tmp/raw" "$output"
else
  symbol=void_a64_neon_${kind/-/_}
  [[ "$format" == macho-* ]] && symbol=_$symbol
  bash scripts/package_arm64_code.sh "$tmp/raw" "$tmp/result" "$format" --symbol "$symbol"
  cp "$tmp/result" "$output"
fi
