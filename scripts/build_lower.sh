#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "$(uname -s)" in
    Darwin) compiler=build/native/voidc-macos; suffix=macho; flags=(-arch x86_64); nasmflags=(-f macho64 --prefix _); hostflags=(-f macho64 -DVOID_DARWIN=1);;
    Linux) compiler=build/native/voidc-linux; suffix=elf; flags=(-m64); nasmflags=(-f elf64); hostflags=(-f elf64);;
    *) exit 2;;
esac
mkdir -p build/native
tmp=$(mktemp -d build/native/.lower.XXXXXX)
trap 'rm -rf "$tmp"' EXIT
[[ -x "$compiler" ]] || bash scripts/build_unix.sh
"$compiler" compiler/unix/lower/emit.void "$tmp/lower.$suffix.o"
"$compiler" compiler/ir/lower.void "$tmp/linear.$suffix.o"
"$compiler" compiler/ir/opt_simd.void "$tmp/opt_simd.$suffix.o"
"$compiler" compiler/ir/isel_a64.void "$tmp/isel_a64.$suffix.o"
"$compiler" compiler/unix/lower/bind.void "$tmp/bind.$suffix.o"
"$compiler" compiler/unix/lower/project.void "$tmp/project.$suffix.o"
"$compiler" compiler/unix/lower/quotient.void "$tmp/quotient.$suffix.o"
"$compiler" compiler/unix/lower/proof.void "$tmp/proof.$suffix.o"
"${NASM:-nasm}" "${nasmflags[@]}" compiler/unix/lower/io.asm -o "$tmp/io.o"
"${CC:-cc}" "${flags[@]}" "$tmp/io.o" "$tmp/lower.$suffix.o" "$tmp/linear.$suffix.o" "$tmp/opt_simd.$suffix.o" "$tmp/isel_a64.$suffix.o" "$tmp/bind.$suffix.o" "$tmp/project.$suffix.o" "$tmp/proof.$suffix.o" "$tmp/quotient.$suffix.o" -o "$tmp/lower"
[[ -s "$tmp/lower" ]]
mv -f "$tmp/lower" build/native/void-lower
# Link the self-hosted lower routines into the bootstrap host at build time.
if [[ $suffix == macho ]]; then
    # The linked lower is PIE with no imports and a zero-filled data segment.
    # Preserve its contiguous TEXT/DATA distance in the flat Mach-O host.
    textsize=$(otool -l build/native/void-lower | awk '/segname __TEXT/{getline; getline; print $2; exit}')
    datasize=$(otool -l build/native/void-lower | awk '/segname __DATA/{getline; getline; print $2; exit}')
    textbase=$(otool -l build/native/void-lower | awk '/segname __TEXT/{getline; print $2; exit}')
    entry=$(nm build/native/void-lower | awk '$3=="_lower_from_memory"{print "0x"$1; exit}')
    dd if=build/native/void-lower of="$tmp/lower.text" bs=4096 count=$((textsize/4096)) 2>/dev/null
    "${NASM:-nasm}" -w-pp-macro-redef-multi -f bin -DVOID_DARWIN=1 -DVOID_FUSED_HOST=1 \
        -DLOWER_BSS_SIZE="$((datasize))" -DLOWER_ENTRY_OFFSET="$((entry-textbase))" \
        -DLOWER_IMAGE="\"$tmp/lower.text\"" compiler/unix/host.asm -o "$tmp/fused"
    chmod +x "$tmp/fused"
else
    "${NASM:-nasm}" -w-pp-macro-redef-multi -f elf64 -DVOID_FUSED_HOST=1 -DVOID_FUSED_ELF=1 compiler/unix/host.asm -o "$tmp/host.o"
    ld -e void_host_entry "$tmp/host.o" "$tmp/io.o" "$tmp/lower.$suffix.o" "$tmp/linear.$suffix.o" "$tmp/opt_simd.$suffix.o" "$tmp/isel_a64.$suffix.o" "$tmp/bind.$suffix.o" "$tmp/project.$suffix.o" "$tmp/proof.$suffix.o" "$tmp/quotient.$suffix.o" -o "$tmp/fused"
fi
mv -f "$tmp/fused" build/native/voidc-fused
