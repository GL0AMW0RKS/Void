# Native Targets and Hybrid Projects

> For the delivery overview, see `docs/DELIVERY.md` (including measured performance and platform numbers).

As of 2026-12-13, Void's handwritten x86-64 compiler can generate the following formats. The output file's suffix is chosen based on the target. The file header, entry point, machine code, and system calls of Unix standalone programs are written by the repository code. macOS's Mach-O declares the system loader and libSystem.

| Target | Executable | Linkable modules | Verification environment |
|---|---|---|---|
| Windows x64 | PE32+, default or `.exe` | Unix C ABI features limited to the two targets below | PE structure and behavior tests |
| macOS x86-64 | `.macho` | `.macho.o`, Mach-O symbols and branch relocations | Actually run on Apple Silicon via Rosetta |
| Linux x86-64 | `.elf` | `.elf.o`, ELF symbols and PLT32 relocations | Local Unicorn executes the compiler, artifacts, and C ABI programs; native Linux checks are wired into CI |

The Unix standalone entry points support parameterless integer functions `fn main()` and state programs beginning with `state`. The ordinary function subset supports integer computation, internal functions, loops, and integer output. Windows string, heap container, and file APIs have not yet been ported to the Unix scalar backend. These limitations apply to the scalar backend that writes object files directly.

## Unix hosted path

`scripts/voidc` can generate VIR through the Unix host compiler, then `void-lower` generates target assembly and links the runtime. arm64 and x86_64 have been run on macOS.

```sh
scripts/voidc build --arch arm64 compiler/tests/e2e/map_strings.void -o build/native/map_strings-arm64
file build/native/map_strings-arm64
build/native/map_strings-arm64 | cmp - compiler/tests/e2e/map_strings.expected
scripts/check_lower_abi.sh arm64 x86_64
```

Floating-point external declarations can be written `extern fn scale(x: float) -> float`. When calling a C variadic function, the Void declaration lists all arguments and types for this call, and the project's `native.varargs` records the function name and fixed argument count. For example, `{"total":1}` means the first argument is fixed and subsequent arguments are passed according to the target platform's variadic ABI. For complete C-side argument retrieval and output assertions, see `scripts/check_lower_abi.sh`. The ARM64 State source path has been executed on Apple Silicon and cross-emits Linux ELF objects; this local machine cannot verify Linux ARM64 native execution. Cross-target QEMU checks are available on compatible x86 Linux hosts.

## reproduce

Execute the following commands from the root directory of the repository. The first one builds two copies of the host compiler using NASM, and the second one uses the current system's x86-64 ABI to verify mixed compilation and full state loading.

```sh
scripts/build_unix.sh
scripts/check_unix.sh
python3 tools/emu/check_linux.py
```

macOS can compile and run the examples directly. Linux x86-64 uses `voidc-linux` and the `.elf` suffix.

```sh
build/native/voidc-macos compiler/state/examples/world.void build/native/world.macho
build/native/world.macho > /tmp/world.txt
```

## Link the state program to the host

After compiling [world.void](../compiler/state/examples/world.void) to an object, the collection name `units` corresponds to the C entry point `int void_run_units(int output_fd)`. C++ declarations need `extern "C"`. Each call starts from the initial state, outputs decimal text, and the file descriptor still belongs to the caller. When linking multiple state objects in the same process, use different collection names.

```sh
build/native/voidc-macos compiler/state/examples/world.void build/native/world.macho.o
printf '%s\n' 'extern int void_run_units(int);' 'int main(void) { return void_run_units(1); }' > build/native/driver.c
cc -arch x86_64 build/native/driver.c build/native/world.macho.o -o build/native/driver
build/native/driver > build/native/world.txt
```

For Linux x86-64, the corresponding pieces are `voidc-linux`, `.elf.o`, and `cc -m64`. The [entry assembly](../compiler/unix/state_object.inc) creates a separate anonymous mapping for each call, and releases the state and dynamic code before returning. It returns 0 on success and 1 on state error, allocation failure, write failure, or release failure. When JIT is unavailable it can fall back to a static implementation. Data already written is not rolled back, and pipe closure follows the host's SIGPIPE handling. These ordinary calls do not retain collections between calls. The streaming object interface below supplies read-only input words.

## Multilingual project

Declare external symbols inside a Void module with `extern fn score(a,b,c,d,e,f,g,h)`. Imports and exports use the x86-64 System V C ABI; the current convention is 0 to 12 fixed 64-bit integer arguments and one 64-bit integer return value. Floating point, structs, varargs, cross-boundary exceptions, and foreign-language runtime initialization are still to be extended. Standalone Unix executables do not yet resolve external symbols, so programs containing external declarations must be compiled to object files.

The [mixed-language example](../examples/mixed/) calls Void's adjusted from C's main, and Void then calls score in a C static library by name. The final output is `204 55 212`. The Void front end, ABI conversion, and object emission are all implemented in the repository. The example uses the system C toolchain to compile C, create the archive, and perform the final link.

```sh
build/native/voidc-macos examples/mixed/math.void build/native/math.macho.o
cc -arch x86_64 -O2 -c examples/mixed/score.c -o build/native/score.o
ar rcs build/native/libscore.a build/native/score.o
cc -arch x86_64 examples/mixed/main.c build/native/math.macho.o build/native/libscore.a -o build/native/mixed
build/native/mixed
```

## Streaming Input and Multiplexed Workspace (G10 / G12)

[phases2.void](../compiler/state/examples/phases2.void) and [visibility.void](../compiler/state/examples/visibility.void) use `input()`. Each evaluation reads one native u32 in order. This syntax requires state object output; x86-64 and the new ARM64 State source path both export the feed API. The first attempt to read a null pointer or exhausted data returns an error; an unconsumed tail is allowed to exist. State objects with input export the `void_feed_` entry point, while programs without input still export `void_run_`. The following are the C declarations for collection `jobs`.

```c
#include <stddef.h>
#include <stdint.h>
int void_feed_jobs(int fd, const uint32_t *words, size_t count);
size_t void_bytes_jobs(void);
int void_work_jobs(int fd, const uint32_t *words, size_t count,
                   void *scratch, size_t bytes);
```

Both call entry points return 0 for success and 1 for failure. The input must remain valid and read-only for the duration of the call, and `count` is in words. The workspace is provided by the caller and must be at least `void_bytes_jobs()` bytes and 16-byte aligned on ARM64; it must not overlap the input or be used by another call currently executing. Objects without input likewise export `void_bytes_` and `void_work_`; pass NULL and 0. The ordinary entry point allocates and releases a fresh arena (anonymous mapping on the x86 implementation, heap allocation on ARM64). Caller workspace contents are scratch, not a stable snapshot; capacity/alignment failures are rejected before writes and each accepted subsequent call starts from the initial state. Input words and file descriptor ownership are preserved. The current general path clears the entire workspace; only streaming group aggregation that is proven to eliminate the original rows skips clearing the row area. Workspace capacity still includes space reserved for the maximum number of slots. It does not retain collections, JIT code, or search history between calls.


## Native ARM64 State source and machine-code IR entry

On supported x86 bootstrap hosts (including Apple Silicon using Rosetta), standalone State source defaults to the self-hosted Void/NASM state frontend. It lowers State statements into checked VSI records, runs the native IR optimizer/register selector and emits dynamic AArch64 machine bytes. The native ABI/runtime wrapper and symbolic branch relocations are assembled/linked with the platform toolchain. The former assembly code generator remains a capacity fallback. Ordinary non-State Void programs still use the existing VIR lowerer.

```sh
scripts/voidc run --arch=arm64 compiler/state/examples/ratings.void
scripts/voidc build --arch=arm64 --emit=object compiler/state/examples/visibility.void -o visibility.o
cc -arch arm64 visibility.o driver.c -o visibility   # macOS; driver.c defines main
scripts/voidc build --target=linux --arch=arm64 --emit=object compiler/state/examples/ratings.void -o ratings-linux.o
VOID_STATE_MACHINE_IR=1 VOID_STATE_TRACE_BACKEND=1 VOID_STATE_MACHINE_IR=1 VOID_ARM64_FULL_DIFF=1 bash compiler/tests/arm64/check_native_state_frontend.sh
```

Standalone input programs must be built as objects and linked by a caller using the feed API above. This route supports state table declarations, min/max grouped queries, unsigned expressions, lexical variables, loops, RNG, put/update, each, print/batch, delete and dump. It exports run/feed/workspace entry points as appropriate. Fast paths are deliberately guarded: observer-free whole-loop each can fuse drift and try runtime-verified affine virtual columns; exact paired input updates can stream; direct power-of-two RNG updates can scatter; a complete reduction-only three-column stream followed by all group queries, such as visibility.void, can fold into packed keys after validating the input range. Other forms retain scalar behavior. Unsupported syntax or mixed/proof/shared State output fails explicitly. The ARM64 path has an adaptive packed-winner/membership index, dense NEON grouping, verified modular affine reduction and guarded Fold/Stream/Scatter/Drift/Virtual lowering. It does not yet share every x86 JIT policy; explicit plan syntax preserves results, not an identical tuning strategy.

Set `VOID_NATIVE_ARM64_STATE=0` to opt out; `VOID_EXPERIMENTAL_ARM64_STATE=1` selects the separate Python build-time reference unless native is explicitly enabled. The default native path requires no Python compiler/runtime implementation. Set `VOID_STATE_MACHINE_IR=1` to require machine-code IR and fail on capacity, or `0` to select the independent native assembly path. The default `auto` can fall back only when the frontend explicitly reports IR capacity; syntax errors and machine backend errors fail. `VOID_STATE_TRACE_BACKEND=1` reports the actual path. The source path uses memory-backed lexical slots (up to 128) and reused virtual registers; VSI currently supports up to 64 virtual registers, 256 CFG blocks and 4096 records.

The same checked raw State IR backend is also accessible directly, without the source frontend or its ABI/runtime wrapper:

```sh
scripts/voidc state-ir input.vsi output.bin raw
scripts/voidc state-ir input.vsi output.o elf-object --symbol main
# Symbolic external calls require a validated --symbols map.tsv.
```

The source/installer kit includes the native frontend sources/templates and build scripts. npm payloads include those sources and scripts plus the host executables when built for the package. The current main branch does not contain the historical root installer templates. To build a legacy installer kit, provide an existing verified template directory explicitly: `VOID_INSTALLER_TEMPLATE_DIR=/path/to/templates bash scripts/package.sh /path/to/output`. No deleted root templates are restored automatically.
