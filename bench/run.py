#!/usr/bin/env python3
"""Reproduce the Void performance baseline (wall-clock medians)."""
import argparse
import json
import os
import platform
import shlex
import shutil
import statistics
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CASES = ROOT / 'bench/cases'
OUT = ROOT / 'build/bench'
LANGS = ('void', 'rs', 'go')
EXPECTED = {
    'hello': 'hello, void',
    'primes_100': '25',
    'primes_1e7': '664579',
    'sum_serial': '202067755460992',
    'sum_parallel': '202067755460992',
    'spawn_empty': '0',
    'spawn_latency_1k': '0',
}


def run(args, **kwargs):
    return subprocess.run(args, cwd=ROOT, check=True, **kwargs)


def output(args):
    return run(args, stdout=subprocess.PIPE, text=True).stdout.strip()


def compile_command(lang, case, dest):
    source = str(CASES / (case + '.' + lang))
    if lang == 'void':
        return [os.environ.get('VOIDC', str(ROOT / 'scripts/voidc')), 'build', source, '-o', str(dest)]
    if lang == 'rs':
        return ['rustc', '-C', 'opt-level=3', source, '-o', str(dest)]
    return ['go', 'build', '-o', str(dest), source]


def measure(name, command, runs, warmup=0, prepare=None):
    path = OUT / (name + '.json')
    args = ['hyperfine', '--runs', str(runs), '--warmup', str(warmup), '--export-json', str(path)]
    if prepare:
        args += ['--shell=default', '--prepare', prepare]
    else:
        args += ['-N']
    run(args + [shlex.join(command)])
    result = json.loads(path.read_text())['results'][0]
    if 'measurements' in result:
        samples = [x['time_wall_clock']['value'] for x in result['measurements']]
    else:
        samples = result['times']
    return {'median_ms': statistics.median(samples) * 1000, 'samples_ms': [x * 1000 for x in samples]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--quick', action='store_true', help='five measured runs instead of twenty')
    args = parser.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    runs = 5 if args.quick else 20
    metadata = {
        'machine': platform.machine(), 'os': platform.platform(),
        'cpu': output(['sysctl', '-n', 'machdep.cpu.brand_string']) if platform.system() == 'Darwin' else next(line.split(':', 1)[1].strip() for line in Path('/proc/cpuinfo').read_text().splitlines() if line.startswith('model name')),
        'voidc': output([os.environ.get('VOIDC', str(ROOT / 'scripts/voidc')), 'version']),
        'rustc': output(['rustc', '--version']), 'go': output(['go', 'version']),
        'hyperfine': output(['hyperfine', '--version']), 'runs': runs,
    }
    measurements = {}
    sizes = {}
    for lang in LANGS:
        # Build the compiler and verify each workload before timing it.
        for case, expected in EXPECTED.items():
            binary = OUT / (case + '-' + lang)
            run(compile_command(lang, case, binary))
            actual = output([str(binary)])
            if actual != expected:
                raise SystemExit(f'{case}/{lang}: expected {expected!r}, got {actual!r}')
        hello = OUT / ('hello-' + lang)
        cold = compile_command(lang, 'hello', hello)
        # Only Void's runtime cache is cleared; Rust/Go use their standard caches.
        prep = 'rm -rf ~/.cache/void' if lang == 'void' else None
        measurements[f'{lang}.compile_cold'] = measure(f'{lang}-compile-cold', cold, runs, prepare=prep)
        measurements[f'{lang}.compile_hot'] = measure(f'{lang}-compile-hot', cold, runs, warmup=3)
        stripped = OUT / ('hello-' + lang + '-stripped')
        shutil.copyfile(hello, stripped)
        run(['strip', '-x', str(stripped)] if platform.system() == 'Darwin' else ['strip', str(stripped)])
        sizes[lang] = stripped.stat().st_size
        for case in EXPECTED:
            binary = OUT / (case + '-' + lang)
            measurements[f'{lang}.{case}'] = measure(f'{lang}-{case}', [str(binary)], runs, warmup=5)
    result = {'metadata': metadata, 'measurements': measurements, 'stripped_hello_bytes': sizes}
    (OUT / 'results.json').write_text(json.dumps(result, indent=2) + '\n')
    lines = ['| Benchmark | Void | Rust | Go |', '|---|---:|---:|---:|']
    labels = {'compile_cold': 'Cold compile (hello)', 'compile_hot': 'Hot compile (hello)', 'hello': 'Process startup (hello)', 'primes_100': 'Primes (N=100)', 'primes_1e7': 'Prime sieve (N=10M)', 'sum_serial': 'Serial sum (20M)', 'sum_parallel': 'Parallel sum (4×5M)', 'spawn_empty': 'Empty parallel callback (4 shards)', 'spawn_latency_1k': '1000× empty dispatch (in-process)'}
    for key, label in labels.items():
        lines.append('| ' + label + ' | ' + ' | '.join(f'{measurements[f"{lang}.{key}"]["median_ms"]:.3f} ms' for lang in LANGS) + ' |')
    per_call = []
    for lang in LANGS:
        net_us = max(0.0, measurements[f'{lang}.spawn_latency_1k']['median_ms'] - measurements[f'{lang}.hello']['median_ms'])
        per_call.append(f'{net_us:.2f} µs')
    lines.append('| Single empty dispatch (net/call) | ' + ' | '.join(per_call) + ' |')
    lines.append('| Stripped hello size | ' + ' | '.join(f'{sizes[lang]} B' for lang in LANGS) + ' |')
    markdown = '\n'.join(lines) + '\n'
    (OUT / 'report.md').write_text(markdown)
    print(markdown)


if __name__ == '__main__':
    main()
