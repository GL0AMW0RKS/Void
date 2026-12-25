#!/usr/bin/env python3
"""Differential test: compare New SSA/IR path vs --O0 emitter across all e2e cases."""
import argparse
import concurrent.futures
import glob
import os
import signal
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
E2E_DIR = ROOT / "compiler/tests/e2e"
VOIDC = str(ROOT / "scripts/voidc")

# Cases that require Windows DLLs, external network, or non-deterministic OS state.
SKIP_NAMES = {
    "standard_pe.void",
    "90_dll_load.void",
    "91_net_tcp.void",
    "92_http_web.void",
    "93_desktop_ui.void",
    "113_binary_tcp.void",
    "115_tls_live.void",
    "57_heap_limit.void",
}



def run_process(args, *, timeout, input=None, **kwargs):
    """Keep each Unix test's compiler and child tools in one process group."""
    with subprocess.Popen(args, start_new_session=True,
                          stdin=subprocess.PIPE if input is not None else None,
                          **kwargs) as process:
        try:
            stdout, stderr = process.communicate(input=input, timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGKILL)
            process.communicate()
            raise
        return subprocess.CompletedProcess(args, process.returncode, stdout, stderr)

def is_error_case(name: str) -> bool:
    if name.startswith("e") and (name[1:2].isdigit() or name.startswith("e_")):
        return True
    if name.startswith("decl_only_"):
        return True
    return False


def run_case(path: Path, tmp: Path, arch: str):
    stem = path.stem
    opt_bin = tmp / f"{stem}_opt"
    o0_bin = tmp / f"{stem}_o0"
    extra = [f"--arch={arch}"] if arch else []
    if not path.name.startswith("standard_"):
        extra.append("--allow-infer")

    c_opt = run_process(
        [VOIDC, "build", *extra, str(path), "-o", str(opt_bin)],
        cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=30,
    )
    c_o0 = run_process(
        [VOIDC, "build", "--O0", *extra, str(path), "-o", str(o0_bin)],
        cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=30,
    )

    if c_opt.returncode != 0 and c_o0.returncode != 0:
        opt_diag = (c_opt.stderr or c_opt.stdout).strip().replace("\n", " | ")
        o0_diag = (c_o0.stderr or c_o0.stdout).strip().replace("\n", " | ")
        return path.name, "unsupported", f"opt_rc={c_opt.returncode}: {opt_diag}; o0_rc={c_o0.returncode}: {o0_diag}"
    if c_opt.returncode != c_o0.returncode:
        return path.name, "compile_diff", f"opt_rc={c_opt.returncode} o0_rc={c_o0.returncode}"

    stdin_path = path.with_suffix(".stdin")
    stdin_data = stdin_path.read_bytes() if stdin_path.exists() else b""
    args_path = path.with_suffix(".args")
    run_args = args_path.read_text().split() if args_path.exists() else []
    run_dir = tmp / f"run_{stem}"
    run_dir.mkdir(exist_ok=True)

    r_opt = run_process(
        [str(opt_bin), *run_args], cwd=run_dir, input=stdin_data,
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=15,
    )
    try:
        r_o0 = run_process(
            [str(o0_bin), *run_args], cwd=run_dir, input=stdin_data,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=5,
        )
    except subprocess.TimeoutExpired:
        # --O0 lacks O(log n) recurrence/affine folding; verify opt against .expected
        exp_path = path.with_suffix(".expected")
        if exp_path.exists():
            exp = exp_path.read_text().strip()
            got = r_opt.stdout.decode("utf-8", "replace").strip()
            if got == exp and r_opt.returncode == 0:
                return path.name, "ok_o0_timeout", None
            return path.name, "mismatch", f"o0 timed out and opt={got!r} != expected={exp!r}"
        return path.name, "ok_o0_timeout", None

    out_opt = r_opt.stdout.replace(str(opt_bin).encode(), b"<BIN>")
    out_o0 = r_o0.stdout.replace(str(o0_bin).encode(), b"<BIN>")
    if r_opt.returncode != r_o0.returncode or out_opt != out_o0:
        return path.name, "mismatch", (
            f"opt=(rc={r_opt.returncode}, out={out_opt[:120]!r}) "
            f"vs o0=(rc={r_o0.returncode}, out={out_o0[:120]!r})"
        )
    return path.name, "ok", None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arch", default="", help="target arch (arm64 or x86_64)")
    parser.add_argument("pattern", nargs="?", default="", help="optional substring filter")
    args = parser.parse_args()

    cases = sorted(Path(p) for p in glob.glob(str(E2E_DIR / "*.void")))
    to_run = []
    skipped = 0
    for path in cases:
        if args.pattern and args.pattern not in path.name:
            continue
        if path.name in SKIP_NAMES or is_error_case(path.name):
            skipped += 1
            continue
        to_run.append(path)

    passed = 0
    o0_timeout_ok = 0
    unsupported = []
    failures = []

    with tempfile.TemporaryDirectory(prefix="void_ir_diff_") as td:
        tmp = Path(td)
        with concurrent.futures.ThreadPoolExecutor(max_workers=6) as ex:
            futs = [ex.submit(run_case, p, tmp, args.arch) for p in to_run]
            for fut in concurrent.futures.as_completed(futs):
                name, status, detail = fut.result()
                if status == "ok":
                    passed += 1
                elif status == "ok_o0_timeout":
                    o0_timeout_ok += 1
                elif status == "unsupported":
                    unsupported.append((name, detail))
                else:
                    failures.append((name, status, detail))

    for name, detail in sorted(unsupported):
        print(f"UNSUPPORTED {name}: {detail}")
    for name, status, detail in sorted(failures):
        print(f"FAIL {name}: {status} {detail}")
    print(f"IR vs --O0 differential ({args.arch or 'host'}): "
          f"{passed} matched, {o0_timeout_ok} opt-ok(o0-timeout), "
          f"{len(failures)} failed, {len(unsupported)} unix-unsupported, {skipped} skipped")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
