# Void syntax audit

## Reproduce

On Apple Silicon macOS, after building the native hosts:
```sh
python3 tools/check_syntax_matrix.py --suite all
python3 tools/check_web_syntax.py
python3 tools/check_web_components.py
python3 tools/emu/run_tests.py --nasm nasm
VOID_ARM64_FULL_DIFF=1 bash compiler/tests/arm64/check_native_state_frontend.sh
python3 tools/check_voidc_cli.py
```

The optional matrix creates isolated output/log directories. It is not a new required CI stage. Each source is tested with an independent expected output or rejection; normal ARM64/x64 optimized and O0 and ARM64 optimized with `VOID_ZERO_LEGACY=1` are separate results. Generated tests cover literal and variable arithmetic (signed operands, bitwise, precedence), all fixed integer widths, function arities 0–12, default/named args, short-circuit side effects, loop and pattern shadowing, recursion/closures, types/structs/unions, maps/lists/arrays, Result propagation, pointer accesses, float conversion, updates/ties/deletes and explicit State main, malformed grammar, and compatibility region boundaries. The existing corpus also covers modules, traits, FFI, networking, files and standard libraries. Web tests execute generated JavaScript with events and real asynchronous promises, not only its syntax. The additional optimizer cases use independent Python integer oracles for signed 64-bit modular arithmetic, byte and wide containers, capacities, empty and reversed ranges, SIMD tails, stride and comparison combinations, aliasing, callbacks, mixed floating-point comparisons, and control-flow joins.

## Verified findings

- Native strict validation now rejects immutable array assignment, reserved bindings, missing type annotations, constant-zero division/remainder, duplicate struct fields, wrong write or call arity and duplicate named arguments.
- Explicit main with top-level statements now preserves execution order and return status; declaration-only programs use an empty native entry. Compatibility region mode is scoped to token position rather than the entire source.
- For/match bindings are scoped and public imported constants are visible without exposing private declarations. Corrected the independent closure oracle: 7 + 3 = 10, not 8. Fixed PE enclosing-local capture priority over same-named globals.
- State explicit main, terminal result and object ABI operate on ARM64 and x64/PE; flat-project packaging includes source/web/dist and excludes the archive itself.
- Native fast-path compilation does not create or overwrite an executable when parsing fails. Timeout tests clean their compiler process groups.
- Web named methods, typed callbacks, simple casts, promise callback rendering and quoted braces are exercised at runtime.
- The new optimization probes reproduced early evaluation of division in two zero-trip loops, a byte-stride conversion overflow for a wide vector, float comparison incorrectly selected by an integer count kernel, loss of the high bit when halving wrapped affine endpoints, and allocation freshness incorrectly crossing a control-flow join. The corresponding transformations now preserve evaluation timing, integer induction and exact modular arithmetic; freshness is block-local.

## Local audit snapshot (2026-12-25)

| Matrix | Configurations | Correct outputs | Correct rejection, exact diagnostic | Rejected, diagnostic differs | Platform fixture excluded | O0 long-running |
|---|---:|---:|---:|---:|---:|---:|
| Existing corpus + syntax examples | 925 | 731 | 142 | 23 | 25 | 4 |
| Generated independent cases | 735 | 605 | 130 | 0 | 0 | 0 |
| **Total (v1.1.3)** | **1660** | **1336** | **272** | **23** | **25** | **4** |

No accepted invalid cases, unexpected compile errors, unexpected runtime output mismatches or strict-native positive coverage gaps remained in these two tested matrices. The four slow O0 configurations are `67_memo_effects` and `72_affine` on both architectures; their optimized results match the independent fixtures. The 23 diagnostic differences remain a limitation, not a clean pass. Windows PE is emulated here; Linux/Windows physical hardware and IA-32 full-language support are not established by this Mac audit. The finite cases do not prove every possible combination of the grammar. Existing real-platform CI jobs are still required to validate those platforms.

Web DOM/Promise tests: 6/6, existing component tests: 14/14. Real Home, Docs and Download compile, and Arena's generated method and callback now appear in JavaScript. Arena's current source is a State demonstration and does not implement an HTTP listener.
