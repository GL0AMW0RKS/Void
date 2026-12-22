"""Fixed shifting-tie trace. Include startup, JIT search and final output."""
import argparse
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from bench_phases import ROOT, build_host, measure

DIGEST = 'c4fa9ef43479f32269eff0ccf17083e94784b5b3d0f9ab23fe5200267bd275d9'
TRACE = ('VOID_TUNE_TRACE','VOID_SHAPE_TRACE')


def compile_void(host, source, out):
    out = out.with_suffix('.macho' if sys.platform == 'darwin' else '.elf')
    subprocess.run([host,source,out],check=True,stdout=subprocess.DEVNULL)
    return [out]


def check_vectors(tmp):
    # A forced winner is only used here, after the usual sample checks.
    # Mix wrapping arithmetic, equal scores, key changes, aliasing and holes.
    host = build_host(tmp, (*TRACE,'VOID_TEST_VECTOR','VOID_DISABLE_DRIFT'))
    nojit = build_host(tmp, ('VOID_DISABLE_TUNE','VOID_DISABLE_VECTOR_EACH','VOID_DISABLE_DRIFT'))
    for direction in ('min','max'):
        for first,second in ((1,14),(14,1)):
            source = tmp/'test.void'
            source.write_text(f"""state t(g,id,s,d)
query win = {direction}(s) by g[1] tie id
for i in 0..2048 {{ put t[i] = (0,i+13,i%3,4294967295) }}
t[1].id = {first}
for cycle in 0..3 {{
    for j in 0..16 {{ each t.s += d print(win(0)) }}
    t[1].id = {second}
    for j in 0..16 {{ each t.s += s print(win(0)) }}
    t[1].id = {first}
}}
t[7].id = 2
t[1].id = 14
for j in 0..6 {{ each t.s += s print(win(0)) }}
t[7].id = 40000
each t.s += s
print(win(0))
t[7].id = 20
t[1].id = {first}
delete t[0]
each t.s += d
print(win(0))
put t[2048] = (0,0,1,0)
each t.s += s
print(win(0))
dump t
""")
            ref = subprocess.check_output(compile_void(nojit,source,tmp/'static'))
            run = subprocess.run(compile_void(host,source,tmp/'test'),capture_output=True,check=True)
            stats = struct.unpack('<12I3Q6I',run.stderr)
            if run.stdout != ref or stats[11] or stats[16] != 6 + (first == 14):
                raise SystemExit(f'family transition failed: {direction} {first} {stats}')
            if stats[19] and not stats[15]:
                raise SystemExit('vector path available but never fused')
            print('validated',direction,'first tie',first,'fused',stats[15],'switches',stats[16])


def main(tmp):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rounds',type=int,default=30)
    parser.add_argument('--min-hand-speedup',type=float)
    parser.add_argument('--compare-tuning',action='store_true')
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error('rounds must be positive')
    check_vectors(tmp)
    mac = sys.platform == 'darwin'
    cpp = tmp/'cpp'
    flags = ['-arch','x86_64'] if mac else ['-m64']
    subprocess.run([os.getenv('CXX','c++'),*flags,'-O3','-std=c++17',
                    ROOT/'tools/state_bench/shapes.cpp','-o',cpp],check=True)
    source = ROOT/'compiler/state/examples/shapes.void'
    host = ROOT/'build/native'/('voidc-macos' if mac else 'voidc-linux')
    commands = {'C++ packed':[cpp], 'C++ split':[cpp,'split'],
                'C++ sparse':[cpp,'sparse'], 'C++ analytic':[cpp,'analytic'],
                'C++ table':[cpp,'table'], 'Void auto':compile_void(host,source,tmp/'auto')}
    commands['Void without drift'] = compile_void(build_host(tmp,'VOID_DISABLE_DRIFT'),source,tmp/'nodrift')
    if args.compare_tuning:
        commands['Void without coefficient reuse'] = compile_void(
            build_host(tmp,'VOID_DISABLE_DRIFT_CACHE'),source,tmp/'uncached')
        for flag in ['OUTLIER','SHAPE_CACHE','STABLE_HORIZON','FUSED_EACH','SCAN_SPAN','PACKED_VECTOR','VECTOR_EACH','TUNE']:
            commands['Void without drift and '+flag] = compile_void(
                build_host(tmp,('VOID_DISABLE_DRIFT','VOID_DISABLE_'+flag)),source,tmp/flag)
    direct = compile_void(build_host(tmp,TRACE),source,tmp/'direct')
    trace = subprocess.run(direct,capture_output=True,check=True)
    counters = struct.unpack('<12I3Q6I',trace.stderr)
    if hashlib.sha256(trace.stdout).hexdigest()!=DIGEST or counters[20]!=(32+(32<<16)):
        raise SystemExit('expected 32 verified progression loops')
    print('untimed progression loops',counters[20]&65535,'descriptor hits',counters[20]>>16)
    probe = compile_void(build_host(tmp,(*TRACE,'VOID_DISABLE_DRIFT')),source,tmp/'probe')
    run = subprocess.run(probe,capture_output=True,check=True)
    stats = struct.unpack('<12I3Q6I',run.stderr)
    print('untimed search rounds',stats[7],'misses',stats[10],'rejects',stats[11],
          'fused',stats[15],'switches',stats[16])
    if hashlib.sha256(run.stdout).hexdigest()!=DIGEST or stats[10:12]!=(0,0) or stats[16]!=31:
        raise SystemExit('unexpected search trace or output')
    for name,cmd in commands.items():
        if hashlib.sha256(subprocess.check_output(cmd)).hexdigest()!=DIGEST:
            raise SystemExit(f'output mismatch: {name}')
    samples = {}
    results = measure(commands,args.rounds,samples=samples)
    for name,value in results.items():
        print(f'{name}: {value:.3f} ms, ratio to auto {value/results["Void auto"]:.3f}x')
    best = min((k for k in results if k.startswith('C++')),key=results.get)
    wins = sum(a<b for a,b in zip(samples['Void auto'],samples[best]))
    print(f'faster than {best} in {wins}/{args.rounds} rounds')
    if args.min_hand_speedup is not None and results[best]/results['Void auto'] < args.min_hand_speedup:
        raise SystemExit('hand-tuned speedup target missed')


if __name__=='__main__':
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
