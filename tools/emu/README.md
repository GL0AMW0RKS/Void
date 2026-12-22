# tools/emu — Host-side compilation/execution test environment

The Void compiler is a pure-assembly Windows PE product, but the code it generates is ordinary x86-64 machine code. This directory runs both the compile and execute stages inside a CPU simulator, so code generation can also be verified on macOS and Linux without a Windows host or MSVC.

## Components

| File | Purpose |
|------|---------|
| `emu_entry.asm` | Test entry point. Reads `input.void`, runs `parse` and `generate_code`, and writes `[code_len][import_offset][machine code]` to `code.bin`. It is not part of the production compiler. |
| `build_flat.py` | Expands `emu_entry.asm` + `parser.asm` + `codegen.asm` into a **single flat binary** (`nasm -f bin`) and reports the `_start` offset. |
| `run_tests.py` | Two-stage runner: (1) runs the compiler under Unicorn with the Linux system-call ABI; (2) maps the generated machine code into memory, intercepts `printf`/`getchar`/`exit` with stub functions, and executes the program entry point. |

## Why the image must be flattened

Under `nasm -f bin`, each `section` is addressed independently starting at 0, so concatenating sections directly would cause them to overwrite one another. `build_flat.py` recursively expands `%include` and removes `section`, `global`, and `extern` directives so that all code and data occupy a single flat address space. The `.bss` space reserved with `resb` therefore also occupies file space (the image is about 1.3 MB).

## Usage

```bash
# One-time setup: pip install unicorn
NASM=/path/to/nasm python3 tools/emu/run_tests.py            # Run all cases
NASM=/path/to/nasm python3 tools/emu/build_flat.py           # Build the flat image only
```

Or use the repository script:

```bash
NASM=/path/to/nasm ./scripts/run_e2e_tests.sh
NASM=/path/to/nasm ./scripts/run_e2e_tests.sh 03_           # Filter by name
```

## Test cases

Each test consists of `compiler/tests/e2e/NAME.void` plus `NAME.expected` (stdout compared byte for byte). Before comparing, the runner strips the `Press any key to exit . . .` prompt emitted by `emit_program_epilogue`.

## Limitations

- This is a **test** environment, not a platform substitute: it implements the Linux system-call table and covers only the system calls the compiler actually uses (`read/write/open/close/fstat/exit`).
- `printf` is interpreted by stub functions (`%lld`, `%s`, and literals), not by the real msvcrt; `getchar` returns 0 (EOF) immediately.
- PE header generation is skipped: the runner executes the code buffer produced by `generate_code` directly. The PE container is handled by `compiler/pe.asm` and covered by its own unit tests.
