"""Calibrate schedules, then compare on fresh runs. Timings include process and dump."""
import argparse
import hashlib
import itertools
import os
from pathlib import Path
import random
import statistics
import struct
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
DIGEST = '9933ec704de4025ae95a53d9850161ce660be331908070f3eab7a36c3edf1aaf'
PLANS = ['scan', 'tree', 'blocks']


def measure(commands, rounds, *, samples=None):
    if samples is None:
        samples = {}
    samples.update({name: [] for name in commands})
    order = list(commands)
    random.Random(941).shuffle(order)
    for _ in range(rounds):
        for name in order:
            start = time.perf_counter_ns()
            subprocess.run(commands[name], check=True, stdout=subprocess.DEVNULL)
            samples[name].append((time.perf_counter_ns()-start)/1e6)
        order = order[1:] + order[:1]
    return {name: statistics.median(values) for name, values in samples.items()}


def build_host(tmp, flag):
    flags = (flag,) if isinstance(flag,str) else flag
    host = tmp / ('-'.join(flags)+'-host')
    defines = ['-DVOID_DARWIN=1'] if sys.platform == 'darwin' else []
    subprocess.run([os.getenv('NASM','nasm'), '-w-pp-macro-redef-multi', '-f','bin',
                    *defines, *('-D'+f+'=1' for f in flags),'compiler/unix/host.asm','-o',host],
                   check=True,cwd=ROOT)
    host.chmod(0o755)
    return host


def main(tmp):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rounds', type=int, default=18)
    parser.add_argument('--min-fixed-speedup', type=float)
    parser.add_argument('--min-hand-speedup', type=float, help='require this ratio against the fastest of all 11 hand-tuned controls')
    parser.add_argument('--compare-tuning', action='store_true', help='also build a static control and an untimed diagnostic executable')
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error('rounds must be positive')
    mac = sys.platform == 'darwin'
    compiler = ROOT / 'build/native' / ('voidc-macos' if mac else 'voidc-linux')
    flags = ['-arch', 'x86_64'] if mac else ['-m64']
    cpp = tmp / 'cpp'
    build = [os.getenv('CXX', 'c++'), *flags, '-O3', '-std=c++17',
             ROOT / 'tools/state_bench/phases.cpp']
    subprocess.run([*build, '-o', cpp], check=True)
    # Diagnostics are a separate build. No clock calls in the timed kernels.
    profile = tmp / 'profile'
    subprocess.run([*build, '-DPHASE_PROFILE', '-o', profile], check=True)
    cpp_plans = {(a,b): [cpp,a,b] for a,b in itertools.product(PLANS,repeat=2)}
    bursts = {f'C++ burst/{p}':[cpp,'burst',p] for p in ('tree','blocks')}
    source = (ROOT / 'compiler/state/examples/phases.void').read_text()
    void = {}
    for plan in ['auto','flat','blocks']:
        path = tmp / (plan+'.void')
        exe = tmp / (plan+('.macho' if mac else '.elf'))
        suffix = '' if plan == 'auto' else ' plan '+plan
        path.write_text(source.replace('tie id','tie id'+suffix,1))
        subprocess.run([compiler,path,exe], check=True, stdout=subprocess.DEVNULL)
        void[plan] = [exe]
    if args.compare_tuning:
        for flag in ['VOID_DISABLE_TUNE','VOID_DISABLE_SCATTER','VOID_DISABLE_BLOCK_HISTORY','VOID_TUNE_TRACE']:
            host = build_host(tmp, flag)
            exe = tmp / (flag+('.macho' if mac else '.elf'))
            subprocess.run([host,tmp/'auto.void',exe],check=True,stdout=subprocess.DEVNULL)
            if flag == 'VOID_DISABLE_BLOCK_HISTORY':
                void['auto without history'] = [exe]
                continue
            if flag == 'VOID_DISABLE_SCATTER':
                void['auto without scatter'] = [exe]
                continue
            if flag == 'VOID_DISABLE_TUNE':
                for plan in ('auto','flat','blocks'):
                    static = tmp / (plan+'-static'+('.macho' if mac else '.elf'))
                    subprocess.run([host,tmp/(plan+'.void'),static],check=True,stdout=subprocess.DEVNULL)
                    void[plan+' without JIT'] = [static]
                continue
            run = subprocess.run([exe],capture_output=True,check=True)
            if hashlib.sha256(run.stdout).hexdigest() != DIGEST:
                raise SystemExit('diagnostic output mismatch')
            counters = struct.unpack('<12I4Q4I',run.stderr)
            print('untimed JIT probe: mode, samples, rounds, winner, uses, misses, rejects',
                  *counters[5:12], 'final costs', *counters[12:16],
                  'generated uses', counters[17], 'vector candidate',counters[18], 'dense writes',counters[19])
            if counters[19] != 8:
                raise SystemExit('expected one fused write loop per cycle')
            if counters[5] != 2 or not counters[7] or not counters[9] or counters[11]:
                raise SystemExit('dense affine JIT search did not complete')
    for name,cmd in {**cpp_plans,**bursts,**void}.items():
        if hashlib.sha256(subprocess.check_output(cmd)).hexdigest() != DIGEST:
            raise SystemExit(f'output mismatch: {name}')
    print('C++ fixed phase totals in ms, excluding setup/dump (dense, sparse)')
    timings = {p: [] for p in PLANS}
    for k in range(9):
        for p in PLANS[k%3:] + PLANS[:k%3]:
            run = subprocess.run([profile,p,p], capture_output=True, check=True)
            if hashlib.sha256(run.stdout).hexdigest() != DIGEST:
                raise SystemExit(f'profile mismatch: {p}')
            timings[p].append(tuple(map(float,run.stderr.split())))
    for p in PLANS:
        print(p, *(f'{statistics.median(t):.3f}' for t in zip(*timings[p])))
    calibration = measure(cpp_plans, 9)
    print('C++ calibration ms, rows dense, columns sparse:', *PLANS)
    for a in PLANS:
        print(a, *(f'{calibration[a,b]:.3f}' for b in PLANS))
    fixed = min(((p,p) for p in PLANS),key=calibration.get)
    # The phase-aware tuner may keep the same implementation in both phases.
    tuned = min(calibration,key=calibration.get)
    # Always time a different-plan schedule too, even if calibration picked
    # the fixed plan twice. Keep its result separate from the tuner decision.
    switched = min(((a,b) for a,b in cpp_plans if a != b),key=calibration.get)
    # Calibration predicts a schedule, but never excludes a hand-written
    # candidate from the performance gate.
    compare = {f'C++ {a}/{b}':cmd for (a,b),cmd in cpp_plans.items()}
    compare.update(bursts)
    compare.update({'Void '+p: cmd for p,cmd in void.items()})
    samples = {}
    results = measure(compare,args.rounds,samples=samples)
    for name,value in results.items():
        print(f'{name}: {value:.3f} ms')
    def ratio(pair):
        return results['C++ '+'/'.join(pair)] / results['Void auto']
    print(f'vs fixed {fixed}: {ratio(fixed):.3f}x, vs phase-aware {tuned}: {ratio(tuned):.3f}x')
    print(f'vs explicitly switched {switched}: {ratio(switched):.3f}x')
    fastest = min((name for name in results if name.startswith('C++ ')), key=results.get)
    hand_ratio = results[fastest]/results['Void auto']
    print(f'vs fastest {fastest}: {hand_ratio:.3f}x')
    paired = [cpp_ms/void_ms for cpp_ms,void_ms in
              zip(samples[fastest], samples['Void auto'])]
    print(f'rounds faster than {fastest}: {sum(x > 1 for x in paired)}/{len(paired)}, '
          f'median paired ratio {statistics.median(paired):.3f}x')
    if args.compare_tuning:
        print('Void auto history vs history disabled: %.3fx' %
              (results['Void auto without history']/results['Void auto']))
        print('Void auto scatter vs scalar writes: %.3fx' %
              (results['Void auto without scatter']/results['Void auto']))
        for plan in ('auto','flat','blocks'):
            name = 'Void '+plan
            print(f'{name} JIT vs same index without JIT: %.3fx' %
                  (results[name+' without JIT']/results[name]))
    if args.min_fixed_speedup is not None and ratio(fixed) < args.min_fixed_speedup:
        raise SystemExit('fixed-plan speedup target missed')
    if args.min_hand_speedup is not None and hand_ratio < args.min_hand_speedup:
        raise SystemExit('hand-tuned speedup target missed')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
