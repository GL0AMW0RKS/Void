#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
if [[ $(uname -s) != Darwin || $(uname -m) != arm64 ]]; then
  echo 'Requires Apple Silicon macOS for native execution' >&2
  exit 1
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
nasm -f macho64 compiler/tests/arm64/cfg_host.asm -o "$tmp/host.o"
clang -arch x86_64 -Wall -Wextra -Werror compiler/tests/arm64/check_native_cfg.c "$tmp/host.o" -o "$tmp/generate"
cat > "$tmp/run.c" <<'C'
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
extern uint64_t generated(void);
int main(int argc,char **argv) {
 if(argc!=2) return 1;
 uint64_t n=strtoull(argv[1],NULL,10), expected=n*(n+1)/2;
 uint64_t actual=generated();
 if(actual!=expected) { fprintf(stderr,"FAIL n=%llu actual=%llu expected=%llu\n",(unsigned long long)n,(unsigned long long)actual,(unsigned long long)expected); return 1; }
 return 0;
}
C
for n in 0 1 2 7 100 65537; do
 "$tmp/generate" "$n" "$tmp/code.bin"
 printf '.text\n.p2align 2\n.globl _generated\n_generated:\n.incbin "%s/code.bin"\n' "$tmp" > "$tmp/code.S"
 clang -arch arm64 "$tmp/run.c" "$tmp/code.S" -o "$tmp/run"
 /usr/bin/arch -arm64 "$tmp/run" "$n"
done
echo 'PASS: native ARM64 execution of six generated CFG programs'
