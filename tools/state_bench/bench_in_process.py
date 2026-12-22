"""Run the Void state object and the five shapes.cpp controls in one process."""
import argparse
import hashlib
import os
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile
from bench_phases import ROOT, build_host
from bench_shapes import DIGEST


def main(tmp):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rounds',type=int,default=100)
    parser.add_argument('--min-hand-speedup',type=float)
    parser.add_argument('--min-capability-speedup',type=float)
    parser.add_argument('--compare-tuning',action='store_true')
    args = parser.parse_args()
    if not 1<=args.rounds<=100000:
        parser.error('rounds must be in 1..100000')
    mac = sys.platform=='darwin'
    host = ROOT/'build/native'/('voidc-macos' if mac else 'voidc-linux')
    obj = tmp/('items.macho.o' if mac else 'items.elf.o')
    exe = tmp/'bench'
    flags = ['-arch','x86_64'] if mac else ['-m64']
    subprocess.run([host,ROOT/'compiler/state/examples/shapes.void',obj],
                   check=True,stdout=subprocess.DEVNULL)
    controls = {'packed','split','sparse','analytic','table'}
    cases = controls | {'Void'}
    objects = [obj]
    if args.compare_tuning:
        flags.append('-DVOID_COMPARE_TUNING')
        template = (ROOT/'compiler/state/examples/shapes.void').read_text()
        for name,flag in [('jit','DRIFT'),('plain','SHIFTED_INIT'),('eager','DELAYED_DRIFT'),
                          ('delayed','VIRTUAL_COLUMNS'),('exceptions','VIRTUAL_TIE'),
                          ('physical','SINGLE_OVERRIDE'),('triplets','PREFIX_TABLE')]:
            source = tmp/(name+'.void')
            source.write_text(template.replace('items','items_'+name))
            out = tmp/obj.name.replace('items',name)
            prefix = 'VOID_EXPERIMENT_' if flag=='VIRTUAL_TIE' else 'VOID_DISABLE_'
            subprocess.run([build_host(tmp,prefix+flag),source,out],
                           check=True,stdout=subprocess.DEVNULL)
            objects.append(out)
            cases.add(name)
    subprocess.run([os.getenv('CXX','c++'),*flags,'-std=c++17','-O3',
                    ROOT/'tools/state_bench/in_process.cpp',*objects,'-o',exe],check=True)
    streams = subprocess.check_output([exe,'verify'])
    size = 956319
    if len(streams)!=2*len(cases)*size or any(
            hashlib.sha256(streams[i:i+size]).hexdigest()!=DIGEST
            for i in range(0,len(streams),size)):
        raise SystemExit('in-process output mismatch')
    print('verified two complete streams per implementation and a failed write')
    run = subprocess.run([exe,str(args.rounds)],check=True,stdout=subprocess.DEVNULL,
                         stderr=subprocess.PIPE,text=True)
    samples = {}
    for line in run.stderr.splitlines():
        key,*values = line.split()
        if len(values)!=args.rounds or key in samples:
            raise SystemExit('invalid timing record')
        samples[key] = list(map(float,values))
    if set(samples)!=cases:
        raise SystemExit('missing control')
    medians = {k:statistics.median(v) for k,v in samples.items()}
    for k,ms in medians.items():
        print(f'{k}: {ms:.6f} ms  {ms/medians["Void"]:.3f}x')
    best = min(controls,key=medians.get)
    paired = [b/a for a,b in zip(samples['Void'],samples[best])]
    print(f'vs fastest C++ {best}, {sum(x>1 for x in paired)}/{args.rounds} wins, '
          f'median paired ratio {statistics.median(paired):.3f}x')
    print(f'capability axis, Void vs naive packed: {medians["packed"]/medians["Void"]:.3f}x')
    if args.min_capability_speedup is not None and medians['packed']/medians['Void']<args.min_capability_speedup:
        raise SystemExit('in-process capability speedup target missed')
    if args.min_hand_speedup is not None and medians[best]/medians['Void']<args.min_hand_speedup:
        raise SystemExit('in-process hand-tuned speedup target missed')


if __name__=='__main__':
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
