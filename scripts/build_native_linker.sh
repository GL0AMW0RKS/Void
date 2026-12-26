#!/usr/bin/env bash
# Install-time preparation; application linking uses only the native linker.
set -eo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d build/native/.voidlink.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
compile_linker() {
    local bootstrap=$1 lower=$2 mode=$3
    shift 3
    "$bootstrap" tools/voidlink/native_arm64.void "$tmp/main.vir" >/dev/null
    "$lower" "$mode" < "$tmp/main.vir" > "$tmp/main.S"
    "$bootstrap" tools/voidlink/elf_dynamic.void "$tmp/dynamic.vir" >/dev/null
    "$lower" "$mode" < "$tmp/dynamic.vir" > "$tmp/dynamic.S"
    "$bootstrap" tools/voidlink/raw_object.void "$tmp/rawobject.vir" >/dev/null
    "$lower" "$mode" < "$tmp/rawobject.vir" > "$tmp/rawobject.S"
    "$bootstrap" tools/voidlink/object.void "$tmp/object.vir" >/dev/null
    "$lower" "$mode" < "$tmp/object.vir" > "$tmp/object.S"
    "$bootstrap" tools/voidlink/archive.void "$tmp/archive.vir" >/dev/null
    "$lower" "$mode" < "$tmp/archive.vir" | sed -E 's/^(Vbegin|LinBegin) main,/\1 void_archive_init,/' > "$tmp/archive.S"
    "${CC:-cc}" "$@" -I compiler/unix/lower -c "$tmp/main.S" -o "$tmp/main.o"
    "${CC:-cc}" "$@" -I compiler/unix/lower -c "$tmp/archive.S" -o "$tmp/archive.o"
    "${CC:-cc}" "$@" -I compiler/unix/lower -c "$tmp/object.S" -o "$tmp/object.o"
    "${CC:-cc}" "$@" -I compiler/unix/lower -c "$tmp/rawobject.S" -o "$tmp/rawobject.o"
    "${CC:-cc}" "$@" -I compiler/unix/lower -c "$tmp/dynamic.S" -o "$tmp/dynamic.o"
}
case "$(uname -s):$(uname -m)" in
    Darwin:arm64)
        cc -arch arm64 -Wl,-adhoc_codesign tools/voidlink/template_arm64.S build/native/runtime-arm64.o -o build/native/void-template-arm64
        cc -arch arm64 -DVOID_TEMPLATE_THREADS -Wl,-adhoc_codesign tools/voidlink/template_arm64.S build/native/runtime-arm64-threads.o -o build/native/void-template-arm64-threads
        cc -arch arm64 -DVOID_TEMPLATE_OBJECTS -Wl,-adhoc_codesign tools/voidlink/template_arm64.S build/native/runtime-arm64.o -o build/native/void-template-arm64-objects
        cc -arch arm64 -DVOID_TEMPLATE_OBJECTS -DVOID_TEMPLATE_STATE -Wl,-adhoc_codesign tools/voidlink/template_arm64.S build/native/runtime-arm64.o -o build/native/void-template-arm64-state
        cc -arch arm64 -DVOID_TEMPLATE_OBJECTS -DVOID_TEMPLATE_STATE -DVOID_TEMPLATE_THREADS -Wl,-adhoc_codesign tools/voidlink/template_arm64.S build/native/runtime-arm64-threads.o -o build/native/void-template-arm64-state-threads
        cc -arch arm64 -DVOID_TEMPLATE_OBJECTS -DVOID_TEMPLATE_THREADS -Wl,-adhoc_codesign tools/voidlink/template_arm64.S build/native/runtime-arm64-threads.o -o build/native/void-template-arm64-objects-threads
        compile_linker build/native/voidc-macos build/native/void-lower-arm64 a -arch arm64
        "${CC:-cc}" -arch arm64 "$tmp/main.o" "$tmp/archive.o" "$tmp/object.o" "$tmp/rawobject.o" "$tmp/dynamic.o" build/native/runtime-arm64.o -o "$tmp/linker"
        mv "$tmp/linker" build/native/voidlink-arm64
        # Build embeddable linker object for single-process compile+link in voidc-macos-arm64.
        sed -E 's/^(Vbegin|LinBegin) main,/\1 voidlink_init_globals,/; /Vcall voidlink_cli,0,0/d; /Vinitargs/d' "$tmp/main.S" > "$tmp/main_lib.S"
        "${CC:-cc}" -arch arm64 -I compiler/unix/lower -c "$tmp/main_lib.S" -o "$tmp/main_lib.o"
        ld -arch arm64 -r "$tmp/main_lib.o" "$tmp/archive.o" "$tmp/object.o" "$tmp/rawobject.o" "$tmp/dynamic.o" -o "$tmp/voidlink-lib-arm64.o"
        mv "$tmp/voidlink-lib-arm64.o" build/native/voidlink-lib-arm64.o
        # A fresh checkout initially links the weak bootstrap stub. Embed the
        # just-built linker now so source installs and CI use the same fast path.
        bash scripts/build_lower_arm64.sh;;
    Linux:x86_64)
        compile_linker build/native/voidc-linux build/native/void-lower x0 -m64
        "${CC:-cc}" -m64 -c tools/voidlink/hash_linux.S -o "$tmp/hash.o"
        "${CC:-cc}" -m64 "$tmp/main.o" "$tmp/archive.o" "$tmp/object.o" "$tmp/rawobject.o" "$tmp/dynamic.o" "$tmp/hash.o" build/native/runtime-x86_64.o -o "$tmp/linker"
        mv "$tmp/linker" build/native/voidlink-arm64;;
    *) exit 0;;
esac
# Prepare target-ELF runtime objects; voidlink applies their relocations itself.
VOID_SYSTEM_LINK=1 scripts/voidc build --target=linux --arch=arm64 --emit=object compiler/unix/runtime.void -o "$PWD/build/native/runtime-elf-arm64.o"
clang --target=aarch64-linux-gnu -c compiler/unix/syscalls.S -o build/native/syscalls-elf-arm64.o
clang --target=aarch64-linux-gnu -DVOID_THREADS -c compiler/unix/syscalls.S -o build/native/syscalls-elf-arm64-threads.o

clang --target=aarch64-linux-gnu -c tools/voidlink/elf_start_arm64.S -o build/native/elf-start-arm64.o
