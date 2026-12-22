#!/usr/bin/env bash
# Compile and run every examples/syntax/*.void (strict mode) and compare stdout
# with the matching .expected file. Files ending in _lib.void / lib_*.void are
# helper modules, not standalone programs.
set -uo pipefail
cd "$(dirname "$0")/.."

python3 - <<'PY'
import glob, os, sys
sys.path.insert(0, "tools/emu")
import run_tests as rt

failed = 0
total = 0
for src in sorted(glob.glob("examples/syntax/*.void")):
    name = os.path.basename(src)
    if name.startswith("lib_"):
        continue
    total += 1
    data = open(src, "rb").read()
    try:
        man, st = rt.run_compiler(data, 0, base_dir=os.path.dirname(src))
    except Exception as exc:
        print(f"FAIL {name}: compiler crashed ({exc})")
        failed += 1
        continue
    if man is None:
        print(f"FAIL {name}: rejected: {st['stdout'].decode().strip()[:80]}")
        failed += 1
        continue
    out, code = rt.run_generated(man)
    exp_path = src[:-5] + ".expected"
    if not os.path.isfile(exp_path):
        print(f"FAIL {name}: missing {exp_path}")
        failed += 1
        continue
    expected = open(exp_path, encoding="utf-8").read()
    if out != expected:
        print(f"FAIL {name}: output mismatch")
        print("  expected:", expected[:120].replace("\n", "|"))
        print("  actual  :", out[:120].replace("\n", "|"))
        failed += 1
    else:
        print(f"ok   {name}")
print(f"\n{total - failed} passed, {failed} failed, {total} total")
sys.exit(1 if failed else 0)
PY
