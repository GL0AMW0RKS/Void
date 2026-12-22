"""Time x86-64 executables, including startup and complete decimal output."""
import argparse
import hashlib
import itertools
import sys
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("compiler", type=Path)
cli.add_argument("reference", type=Path, help="x64 release build of native_reference.cpp or queue.cpp")
cli.add_argument("--workload", choices=["world", "queue", "pools"], default="world")
cli.add_argument("--runner", type=Path, help="optional PE host for cross-platform diagnostics")
cli.add_argument("--target", choices=["win64", "macos", "linux"], default="win64")
cli.add_argument("--min-hand-speedup", type=float, metavar="FACTOR",
                 help="fail if median hand-tuned C++ time / Void time is below FACTOR")
cli.add_argument("--rounds", type=int, default=9, help="timed rounds per implementation")
cli.add_argument("--hand-only", action="store_true", help="alternate only the hand-tuned and Void programs during timing")
args = cli.parse_args()
if args.rounds < 1:
    cli.error("--rounds must be positive")
root = Path(__file__).resolve().parents[2]
prefix = [str(args.runner.resolve())] if args.runner else []
cpp = str(args.reference.resolve())
expected = "72cdc4024b884a41e8a576042704366ddafacca1a3b750fef1f5367e5f366ecb"
if args.workload == "queue":
    expected = "3c1ba4d26c0e125c1aa456b35f4941cf0302ac5ceaffc57fc0483af880ffb2e1"
    args.hand_only = True
if args.workload == "pools":
    expected = "f3d1c500534a31172ab347d15b9397c2b885cf9d4d91bc293658c6806b82b565"
    args.hand_only = True
with tempfile.TemporaryDirectory() as tmp:
    suffix = {"win64": ".exe", "macos": ".macho", "linux": ".elf"}[args.target]
    exe = str(Path(tmp, args.workload + suffix))
    subprocess.run([*prefix, str(args.compiler.resolve()), str(root / "compiler/state/examples" / (args.workload + ".void")), exe], check=True)
    commands = [[cpp, "scan"], [cpp, "indexed"], [*prefix, exe]]
    labels = ["C++ scan", "C++ hand-tuned", "Void native"]
    samples = [[], [], []]
    cpu_samples = [[], [], []]
    if sys.platform != "win32":
        import resource

        def child_cpu_ms():
            usage = resource.getrusage(resource.RUSAGE_CHILDREN)
            return (usage.ru_utime + usage.ru_stime) * 1000

    if args.workload == "queue":
        commands[1] = [cpp]
    if args.workload == "pools":
        commands[1] = [cpp, "pools"]
    checked = commands[1:] if args.workload != "world" else commands
    for command in checked:
        # CRT text mode on Windows can use CRLF for exactly the same lines.
        output = subprocess.check_output(command).replace(b"\r\n", b"\n")
        if hashlib.sha256(output).hexdigest() != expected:
            raise SystemExit(f"output mismatch: {command}")
    indices = (1, 2) if args.hand_only else (0, 1, 2)
    orders = list(itertools.permutations(indices))
    for k in range(args.rounds):
        for i in orders[k % len(orders)]:
            if sys.platform != "win32":
                cpu_start = child_cpu_ms()
            start = time.perf_counter_ns()
            subprocess.run(commands[i], stdout=subprocess.DEVNULL, check=True)
            samples[i].append((time.perf_counter_ns()-start)/1e6)
            if sys.platform != "win32":
                cpu_samples[i].append(child_cpu_ms() - cpu_start)
    for i in indices:
        label, values = labels[i], samples[i]
        print(f"{label}: median {statistics.median(values):.3f} ms, range {min(values):.3f}..{max(values):.3f}")

        if cpu_samples[i]:
            print(f"  child CPU median {statistics.median(cpu_samples[i]):.3f} ms")

    tuned_ms, void_ms = map(statistics.median, samples[1:])
    hand_speedup = tuned_ms / void_ms
    if samples[0]:
        print(f"Void speedup over C++ scan: {statistics.median(samples[0]) / void_ms:.3f}x")
    print(f"Void speedup over hand-tuned C++: {hand_speedup:.3f}x")
    wins = sum(v < c for v, c in zip(samples[2], samples[1]))
    print(f"Void faster than hand-tuned C++ in {wins}/{args.rounds} paired rounds")
    if args.min_hand_speedup is not None and hand_speedup < args.min_hand_speedup:
        raise SystemExit(f"hand-tuned target missed: {hand_speedup:.3f}x < {args.min_hand_speedup:g}x")
