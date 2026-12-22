"""Same programs, more ticks. Shows how the measured ratio depends on how much
of the timed window the optimisable phase occupies. Diagnostic only: the epochs
knob changes the workload, so this never replaces the fixed gate."""
import argparse
import hashlib
import os
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from bench_phases import ROOT

CONTROLS = ('split', 'table')


def compile_scaled(tmp, epochs):
    mac = sys.platform == 'darwin'
    host = ROOT/'build/native'/('voidc-macos' if mac else 'voidc-linux')
    flags = ['-arch', 'x86_64'] if mac else ['-m64']
    source = (ROOT/'compiler/state/examples/shapes.void').read_text()
    marker = 'for epoch in 0..16 {'
    if source.count(marker) != 1:
        raise SystemExit('epoch loop has changed')
    scaled = tmp/'scaled.void'
    scaled.write_text(source.replace(marker, f'for epoch in 0..{epochs} {{'))
    void = tmp/('scaled.macho' if mac else 'scaled.elf')
    subprocess.run([host, scaled, void], check=True, stdout=subprocess.DEVNULL)
    control = (ROOT/'tools/state_bench/shapes.cpp').read_text()
    ticks = 24*epochs
    if control.count('epoch<16') != 1 or control.count('tick<=384') != 1:
        raise SystemExit('control loops have changed')
    scaled_control = tmp/'scaled_control.cpp'
    scaled_control.write_text(control.replace('epoch<16', f'epoch<{epochs}')
                                      .replace('tick<=384', f'tick<={ticks}'))
    cpp = tmp/'scaled_control'
    subprocess.run([os.getenv('CXX', 'c++'), *flags, '-std=c++17', '-O3', '-I', ROOT/'tools/state_bench',
                    scaled_control, '-o', cpp], check=True)
    commands = {'Void': [void], **{name: [cpp, name] for name in CONTROLS}}
    return commands, ticks


def main(tmp):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--epochs', type=int, default=512)
    parser.add_argument('--rounds', type=int, default=21)
    args = parser.parse_args()
    if not 1 <= args.epochs <= 65536:
        parser.error('epochs must be in 1..65536')
    if not 2 <= args.rounds <= 1000:
        parser.error('rounds must be in 2..1000')
    commands, ticks = compile_scaled(tmp, args.epochs)
    answers = {name: subprocess.check_output(cmd) for name, cmd in commands.items()}
    digests = {name: hashlib.sha256(stream).hexdigest() for name, stream in answers.items()}
    if len(set(digests.values())) != 1:
        raise SystemExit('scaled outputs differ')
    names = list(commands)
    samples = {name: [] for name in names}
    with open(os.devnull, 'wb') as null:
        for r in range(args.rounds):
            for name in names[::1 if r % 2 == 0 else -1]:
                started = time.perf_counter()
                subprocess.run(commands[name], stdout=null, stderr=subprocess.DEVNULL)
                samples[name].append((time.perf_counter()-started)*1e3)
    medians = {name: statistics.median(values) for name, values in samples.items()}
    print(f'epochs {args.epochs}, ticks {ticks}, rounds {args.rounds}, '
          f'sha256 {digests["Void"][:16]}')
    for name in names:
        print(f'{name}: {medians[name]:.3f} ms')
    for name in CONTROLS:
        wins = sum(a < b for a, b in zip(samples['Void'], samples[name]))
        print(f'Void vs {name}: {medians[name]/medians["Void"]:.3f}x, '
              f'{wins}/{args.rounds} rounds faster')
    print('The optimisable phase grows with ticks; process startup does not.')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
