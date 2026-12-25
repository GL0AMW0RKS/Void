#!/usr/bin/env python3
"""U12: Unified U0-U12 multi-platform architecture verification suite."""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VOIDC = str(ROOT / "scripts/voidc")


def run(cmd, timeout=180):
    return subprocess.run(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=timeout)


def check_dual_arch(src: str, name: str):
    with tempfile.TemporaryDirectory(prefix=f"void_{name}_") as td:
        a64 = Path(td) / f"{name}_a64"
        x64 = Path(td) / f"{name}_x64"
        r1 = run([VOIDC, "build", "--arch=arm64", src, "-o", str(a64)])
        r2 = run([VOIDC, "build", "--arch=x86_64", src, "-o", str(x64)])
        if r1.returncode != 0 or r2.returncode != 0:
            return False, f"build failed (a64={r1.returncode}, x64={r2.returncode})"
        o1 = run([str(a64)])
        o2 = run([str(x64)])
        if o1.returncode != 0 or o2.returncode != 0 or o1.stdout != o2.stdout:
            return False, f"output mismatch a64={o1.stdout!r} x64={o2.stdout!r}"
        return True, f"ARM64 + x86_64 matched ({len(o1.stdout.splitlines())} lines)"


def main():
    checks = []

    # U0: Unified 6-platform target architecture model
    ok, msg = check_dual_arch("compiler/tests/arm64/u0_target_model.void", "u0")
    checks.append(("U0 Target Model (6 platforms)", ok, msg))

    # U4: Target-driven multi-arch register allocation model
    ok, msg = check_dual_arch("compiler/tests/arm64/u4_regalloc_targets.void", "u4")
    checks.append(("U4 Multi-Arch Regalloc Model", ok, msg))

    # U6: 5-ABI lowering specification
    ok, msg = check_dual_arch("compiler/tests/arm64/u6_abi_matrix.void", "u6")
    checks.append(("U6 Platform ABI Matrix (5 ABIs)", ok, msg))

    # U2/U3/U10/U12: Full IR vs --O0 differential suite (124+ cases)
    r = run([sys.executable, "tools/check_ir_diff.py"])
    for line in r.stdout.splitlines():
        if line.startswith(("UNSUPPORTED ", "FAIL ")):
            print(line)
    last = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
    checks.append(("U2/U3/U10/U12 IR vs O0 Diff (ARM64)", r.returncode == 0, last))

    # U5/U7: Win64 PE + Unicorn 170-case behaviour suite
    r = run([sys.executable, "tools/emu/run_tests.py", "--nasm", "nasm"])
    last = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
    checks.append(("U5/U7 Win64 PE Behaviour Suite", r.returncode == 0, last))

    # U7: Self-hosted voidlink assertions (125 cases)
    r = run([sys.executable, "tools/voidlink/check_link.py", "--nasm", "nasm"])
    last = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
    checks.append(("U7 Self-Hosted Voidlink Suite", r.returncode == 0, last))

    # U8/U9/U11: Native Unix runtime, State adapters & ARM64 native host
    r = run(["bash", "scripts/check_unix.sh"])
    last = r.stdout.strip().splitlines()[-1] if r.stdout.strip() else ""
    checks.append(("U8/U9/U11 Native Unix + State + Host", r.returncode == 0, last))

    print("\n=== Void U0-U12 Unified Architecture Verification ===")
    failed = 0
    for title, ok, detail in checks:
        tag = "PASS" if ok else "FAIL"
        if not ok:
            failed += 1
        print(f"  [{tag}] {title:38s} | {detail}")
    print(f"\nSummary: {len(checks) - failed}/{len(checks)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
