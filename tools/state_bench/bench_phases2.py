"""Runtime queue replay. C++ implements the controls, Void supplies native objects.
Only the oracle consumes segment labels. Calibration and test traces are disjoint.
"""
import argparse
import hashlib
import itertools
import os
from pathlib import Path
import random
from statistics import median
import struct
import subprocess as sp
import sys
import tempfile
from bench_phases import ROOT, build_host

PLANS = ('scan','tree','b16','b128','b512')
TRAIN = 20261212
SOURCE = ROOT/'compiler/state/examples/phases2.void'
MAC = sys.platform=='darwin'
HOST = ROOT/'build/native'/('voidc-macos' if MAC else 'voidc-linux')
OPTIONS = ('scalar','staticjit','flat','blocked','singlepair','nolocal')


def build(tmp,ablate=False,trace=False):
    flags = ['-arch','x86_64'] if MAC else ['-m64']
    name = 'probe' if trace else 'benchmark'
    objs = []
    for variant in ('jobs',)+ (OPTIONS if ablate else ()):
        program = SOURCE.read_text().replace('jobs',variant)
        host = HOST
        if trace:
            host = build_host(tmp,'VOID_TUNE_TRACE')
        elif variant in ('scalar','staticjit'):
            host = build_host(tmp,'VOID_DISABLE_STREAM' if variant=='scalar' else 'VOID_DISABLE_TUNE')
        elif variant in ('singlepair','nolocal'):
            host = build_host(tmp,'VOID_DISABLE_STREAM_UNROLL' if variant=='singlepair' else 'VOID_DISABLE_LOCAL_STREAM')
        elif variant in ('flat','blocked'):
            program = program.replace('tie id','tie id plan '+('flat' if variant=='flat' else 'blocks'))
        src = tmp/(name+variant+'.void')
        obj = src.with_suffix('.macho.o' if MAC else '.elf.o')
        src.write_text(program)
        sp.run([host,src,obj],check=True,stdout=sp.DEVNULL)
        objs.append(obj)
    exe = tmp/name
    if ablate:
        flags.append('-DABLATE')
    sp.run([os.getenv('CXX','c++'),*flags,'-O3','-std=c++17',
            ROOT/'tools/state_bench/phases2.cpp',*objs,'-o',exe],check=True)
    return exe


def command(exe,op,seed,cycles,rounds,plans=(0,0,0,0)):
    return [exe,op,*map(str,(seed,cycles,rounds,*plans))]


def verify(exe,seed,cycles,plans,ablate):
    trace = sp.check_output(command(exe,'trace',seed,cycles,1))
    events, = struct.unpack_from('<I',trace)
    output = sp.check_output(command(exe,'verify',seed,cycles,1,plans))
    labels = PLANS+('adaptive','oracle','Void')+(OPTIONS if ablate else ())
    size,rest = divmod(len(output),len(labels))
    if rest or not size:
        raise SystemExit('incomplete streams')
    ref = output[:size]
    if ref.count(b'\n')!=events+3*65536:
        raise SystemExit('wrong answer or dump length')
    digest = hashlib.sha256(ref).hexdigest()
    if (seed,cycles)==(20261213,4):
        if hashlib.sha256(trace).hexdigest()!='f8818001cb3aa536175fa08fc1de05f18f2d62755cf80fd1a13ddca110d2cab2':
            raise SystemExit('frozen trace changed')
        if digest!='c80de7d3b3f07454221704ffff57c940d265378719b08346145a15bb6ffa9cb2':
            raise SystemExit('frozen answers changed')
    for i,label in enumerate(labels):
        if hashlib.sha256(output[i*size:(i+1)*size]).hexdigest()!=digest:
            raise SystemExit('output mismatch '+label)
    print(f'seed {seed} cycles {cycles} events {events} input {hashlib.sha256(trace).hexdigest()}')
    print(f'{len(labels)} equal output streams of {size} bytes SHA256 {digest}',flush=True)
    return digest


def samples(cmd):
    lines = sp.run(cmd,stdout=sp.DEVNULL,stderr=sp.PIPE,check=True,text=True).stderr.splitlines()
    data = {}
    for line in lines:
        key,*vals = line.split()
        data.setdefault(key,[]).append(tuple(map(float,vals)))
    if any(len(v)!=int(cmd[4]) for v in data.values()):
        raise SystemExit('incomplete timing output')
    return data


def calibrate(exe,rounds,ablate):
    verify(exe,TRAIN,1,(2,0,2,3),ablate)
    times = samples(command(exe,'calibrate',TRAIN,1,rounds))
    grid = [list(map(median,zip(*times[p]))) for p in PLANS]
    winners = [min(range(5),key=lambda i:grid[i][j]) for j in range(4)]
    fixed = winners[3]
    best = [grid[winners[j]][j] for j in range(3)]
    print('training median ms, dense retire local end-to-end')
    for p,row in zip(PLANS,grid):
        print(p,*[f'{v:.6f}' for v in row])
    gap = sum(grid[fixed][:3])/sum(best)
    compromise = min(max(v/b for v,b in zip(row,best)) for row in grid)
    print(f'training stage-only gap {gap:.3f}x, smallest worst-stage regret {compromise:.3f}x')
    # Include the cost of changing plans. Consider keeping the calibrated
    # fixed representation through any subset of phases, including all.
    choices = list(itertools.product(*[sorted({fixed,w}) for w in winners[:3]]))
    costs = {key:[] for key in choices}
    for j in range(rounds):
        for key in choices[j%len(choices):]+choices[:j%len(choices)]:
            run = samples(command(exe,'choose',TRAIN,1,1,(fixed,*key)))
            costs[key].append(run['oracle'][0][0])
    oracle = min(choices,key=lambda k:median(costs[k]))
    print('training fixed',PLANS[fixed],'oracle',*[PLANS[i] for i in oracle],
          'candidate schedules',len(choices),'including rebuilds')
    return (fixed,*oracle),gap,compromise,len(set(winners[:3])),max(best)/min(best)


def compare(ref,void):
    ratios = [a/b for a,b in zip(ref,void)]
    rng = random.Random(219)
    estimates = sorted(median(rng.choices(ratios,k=len(ratios))) for _ in range(2000))
    print(f'{median(ref)/median(void):.3f}x, wins {sum(v>1 for v in ratios)}/{len(ref)}, '
          f'paired {median(ratios):.3f}x bootstrap95 [{estimates[49]:.3f},{estimates[1949]:.3f}]')


def main(tmp):
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--seed',type=int,default=20261213)
    ap.add_argument('--cycles',type=int,default=4)
    ap.add_argument('--rounds',type=int,default=24)
    ap.add_argument('--calibration',type=int,default=5)
    ap.add_argument('--compare-tuning',action='store_true')
    ap.add_argument('--gate',action='store_true',help='require a qualifying trace, 10x over hand controls and 0.95x oracle')
    args = ap.parse_args()
    if not 0<args.seed<2**32 or args.seed==TRAIN or not 1<=args.cycles<=32:
        ap.error('use a nonzero u32 held-out seed, cycles 1..32')
    if not 1<=args.rounds<=1000 or not 1<=args.calibration<=100:
        ap.error('invalid rounds or calibration')
    exe=build(tmp,args.compare_tuning)
    plans,gap,regret,winners,imbalance=calibrate(exe,args.calibration,args.compare_tuning)
    digest=verify(exe,args.seed,args.cycles,plans,args.compare_tuning)
    if args.compare_tuning:
        probe=build(tmp,trace=True)
        run=sp.run(command(probe,'probe',args.seed,args.cycles,1),check=True,capture_output=True)
        if hashlib.sha256(run.stdout).hexdigest()!=digest:
            raise SystemExit('diagnostic output mismatch')
        stats=struct.unpack('<12I4Q4I',run.stderr)
        print('untimed mode, samples, searches, winner, uses, misses, rejects',*stats[5:12],
              'generated uses',stats[17],'dense batches',stats[19],flush=True)
    def measure(op):
        data=samples(command(exe,op,args.seed,args.cycles,args.rounds,plans))
        return {k:[v[0] for v in values] for k,values in data.items()}
    empty=measure('empty')
    full=measure('time')
    print('test median ms, empty trace with initialization and dump F, estimated f, control/Void')
    shares={}
    for k,v in full.items():
        f=median(empty[k])
        shares[k]=1-f/median(v)
        print(f'{k}: {median(v):.6f} F={f:.6f} f={shares[k]:.3f}',end=' ')
        if k!='Void':
            compare(v,full['Void'])
        else:
            print()
    print(f'training distinct stage winners {winners}, longest/shortest best phase {imbalance:.3f}x')
    qualified=gap>=3 and regret>10 and winners==3 and imbalance<=2 and shares['oracle']>=.9
    print('qualification', 'PASS' if qualified else 'FAIL')
    ratios=[median(full[p])/median(full['Void']) for p in (PLANS[plans[0]],'adaptive','oracle')]
    if args.gate and (not qualified or min(ratios[:2])<10 or ratios[2]<.95):
        raise SystemExit('phases2 performance or workload target missed')


if __name__=='__main__':
    with tempfile.TemporaryDirectory() as folder:
        main(Path(folder))
