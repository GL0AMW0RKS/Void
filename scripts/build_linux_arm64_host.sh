#!/usr/bin/env bash
# Cross-bootstrap an actual Linux AArch64 compiler and linker using the
# existing checked VIR frontend and the same self-hosted native lower.
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
case "$(uname -s):$(uname -m)" in
    Darwin:arm64) bootstrap=build/native/voidc-macos; lower=build/native/void-lower-arm64; linker=build/native/voidlink-arm64;;
    Linux:x86_64) bootstrap=build/native/voidc-linux; lower=build/native/void-lower; linker=build/native/voidlink-arm64;;
    *) echo 'Linux ARM64 cross bootstrap requires an existing build host' >&2; exit 2;;
esac
tmp=$(mktemp -d build/native/.linux-arm64-host.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
compile() {
    "$bootstrap" "$1" "$tmp/unit.vir" >/dev/null
    "$lower" l0 < "$tmp/unit.vir" | sed -E 's/^(Vbegin|LinBegin|Vcall) (lr|w16),/\1 void_host_\2,/' > "$tmp/unit.S"
    if [[ ${3:-} != "" ]]; then
        sed "s/^Vbegin main,/Vbegin $3,/" "$tmp/unit.S" > "$tmp/new.S"
        mv "$tmp/new.S" "$tmp/unit.S"
    fi
    clang --target=aarch64-linux-gnu -I compiler/unix/lower -c "$tmp/unit.S" -o "$2"
}
compile compiler/unix/runtime.void "$tmp/runtime.o"
clang --target=aarch64-linux-gnu -c compiler/unix/syscalls.S -o "$tmp/syscalls.o"
clang --target=aarch64-linux-gnu -c tools/voidlink/elf_start_arm64.S -o "$tmp/elf-start.o"
objs=()
for src in compiler/unix/lower/{emit,bind,project,quotient,proof}.void compiler/ir/{lower,opt_simd,isel_a64}.void; do
    obj="$tmp/$(basename "$src" .void).o"
    compile "$src" "$obj"
    objs+=("$obj")
done
clang --target=aarch64-linux-gnu -c compiler/unix/lower/io_arm64_bits.S -o "$tmp/bits.o"
compile compiler/unix/lower/io_arm64.void "$tmp/io.o"
"$linker" --elf-dynamic "$tmp/runtime.o" "$tmp/syscalls.o" "$tmp/lower" "$tmp/elf-start.o" "$tmp/io.o" "${objs[@]}" "$tmp/bits.o"
sed '/^lower_run()$/d; /^\/\/ @end03$/d' compiler/unix/lower/io_arm64.void > "$tmp/driver.void"
sed '/^\/\/ @void03$/d' compiler/unix/native_parser_arm64.void >> "$tmp/driver.void"
compile "$tmp/driver.void" "$tmp/driver.o"
"$linker" --elf-dynamic "$tmp/runtime.o" "$tmp/syscalls.o" "$tmp/compiler" "$tmp/elf-start.o" "$tmp/driver.o" "${objs[@]}" "$tmp/bits.o"
linkobjs=()
for src in tools/voidlink/{native_arm64,archive,object,raw_object,elf_dynamic}.void; do
    obj="$tmp/link-$(basename "$src" .void).o"
    renamed=
    [[ $src != *archive.void ]] || renamed=void_archive_init
    compile "$src" "$obj" "$renamed"
    linkobjs+=("$obj")
done
clang --target=aarch64-linux-gnu -c tools/voidlink/hash_linux.S -o "$tmp/hash.o"
"$linker" --elf-dynamic "$tmp/runtime.o" "$tmp/syscalls.o" "$tmp/linker" "$tmp/elf-start.o" "${linkobjs[@]}" "$tmp/hash.o"
compile compiler/state/arm64/state_frontend.void "$tmp/state-front.o"
clang --target=aarch64-linux-gnu -c compiler/state/arm64/state_frontend_io_arm64.S -o "$tmp/state-io.o"
"$linker" --elf-dynamic "$tmp/runtime.o" "$tmp/syscalls.o" "$tmp/state-front" "$tmp/elf-start.o" "$tmp/state-front.o" "$tmp/state-io.o"
compile compiler/state/arm64/vsi_native.void "$tmp/state-vsi.o"
"$linker" --elf-dynamic "$tmp/runtime.o" "$tmp/syscalls.o" "$tmp/state-vsi" "$tmp/elf-start.o" "$tmp/state-vsi.o"
compile tools/cli_main.void "$tmp/tools.o"
"$linker" --elf-dynamic "$tmp/runtime.o" "$tmp/syscalls.o" "$tmp/tools" "$tmp/elf-start.o" "$tmp/tools.o"
mv "$tmp/tools" build/native/void-tools-linux-arm64
mv "$tmp/state-front" build/native/void-state-linux-arm64
mv "$tmp/state-vsi" build/native/void-state-vsi-linux-arm64
mv "$tmp/lower" build/native/void-lower-linux-arm64
mv "$tmp/compiler" build/native/voidc-linux-arm64
mv "$tmp/linker" build/native/voidlink-linux-arm64
