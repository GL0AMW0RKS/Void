# Progress and Remaining (2026-12-10, actual measurement caliber)

## Zero. General-Purpose Goals (Not Just for Browsers)

The goal is for Void to **be able to write everything that C++ can write**, capable of being compiled and used, with the browser being just one of the applications.
The criteria do not consider 'whether one can write a browser,' but rather whether these **general abilities** are complete:

| General capability | C++ | Void status |
|---|---|---|
| Dynamic containers (growable arrays/maps/strings) | ✅ | ❌ fixed-length arrays + open-addressing map |
| User-defined types (structs/records/unions) | ✅ | ❌ tuples only |
| Logical operators `&& \|\| !` | ✅ | ✅ Done (desugared, non-short-circuit) |
| Pointers and raw memory | ✅ | ❌ bounds-checked arrays only |
| Generics/templates | ✅ | ❌ |
| Modules/namespaces + separate compilation | ✅ | ❌ single file |
| Interop with C/system libraries (FFI) | ✅ | ❌ only 8 kernel32 entry points |
| Threads/atomics/synchronization | ✅ | ❌ |
| Standard library (strings/containers/IO/math/time) | ✅ large | ❌ 16 built-in functions |
| Multi-platform targets (Win/mac/Linux) | ✅ | ❌ Windows PE only |
| Build system/package management | ✅ | ⚠️ `scripts/` + `dist/` |

**This table is the real scorecard for "how much is left."** For the item-by-item order of work, see `ROADMAP_BROWSER.md`
(A2→A6); for platforms, see `PLATFORMS.md`.

## I. Definition of Your Goals

> The user can write a real project in Void, compile it into an EXE that depends on no runtime library, and distribute it to others.

According to this definition, what can **already be done** is: write small to medium-sized programs → compile into a single-file EXE → send it to others
(The other party only needs Windows, no CRT, no DLL, no .NET).

## II. Already achieved (all with enforceable verification)

| Item | Verification command | Result |
|---|---|---|
| Language behavior and compile-time rejections | `./scripts/run_e2e_tests.sh` | 70/70 |
| Compiler-written PE structure | `python3 tools/emu/check_pe.py` | 14/14 |
| Self-written linker | `python3 tools/voidlink/check_link.py` | 25/25 (including two objects) |
| Performance (cycles as target) | `./scripts/run_bench.sh` | 1.86× / 2.17× (relative to C) |

## III. Genuine Remnants (Sorted by "Will Obstruct Users")

### A. Will directly block the language gap of real projects
1. ~~A string cannot be used as a function return value~~ ✅ Completed (literals/pass-through/conditional return/comparison/len all usable)
2. **No dynamic arrays** (`push`/`pop`/grow) — only fixed-length (in progress: `VOID_00228`; `vec(n)` + `len` verified, index read/write blocked on container-type propagation decisions)
3. **No struct/record types** — data modeling can only rely on parallel arrays
4. **Minimal standard library**: only `len/abs/sqrt/to_int/to_float/read_file/write_file/read_line/
   argc/argv/ok/err/is_ok/err_code/map/has`. No formatted output, no sorting, no string search
5. **No modules/namespaces** (`import` is in the keyword table but not implemented)

### B. Release Experience
6. **Never run on a real Windows**: All verification was done in Unicorn emulation (structure + behavior),
   The first run on a real device will definitely have unexpected issues (signature, antivirus, path, console encoding)
7. No install script/version number/release notes (`dist/` has artifacts and docs, but no release process)

### C. Bootstrapping (the ultimate point of 'not borrowing anything ready-made')

(For the performance ceiling and the judgment on "whether a qualitative leap beyond C++ is possible", see `docs/PERFORMANCE_CEILING.md`)
8. `voidas` (assembler, replacing nasm): not started
9. Multi-object linked node copying and cross-object symbol resolution: layout completed, copying/resolution not completed
10. Rewriting the compiler in Void: Not started

## IV. Quantification

- Task Card: DONE **55** / TODO **170**
- But most of the TODOs are legacy fine-grained entries; according to the above standard, **what blocks the 'real projects' is Group A 5 item**
- Rough estimate (based on the completed pace):
  - Group A: 3–8 rounds per item (string return values and dynamic arrays are the most expensive)
  - Group B: Rounds 1–2 (requires a Windows machine)
  - Group C: `voidas` 25–45 rounds, compiler rewrite 30–60 rounds

## Five. An Honest Self-Assessment

I repeatedly said 'the last step,' which is an inaccurate statement. The actual situation is:
- **A single functional line** (such as a linker) is indeed approaching the end
- But the overall goal of 'being able to release real projects' still has a hard gap with the A group 5 project, and has never been tested on a real machine.

From now on, I will report progress according to the 'A/B/C three groups,' and no longer use expressions like 'one step away.'
