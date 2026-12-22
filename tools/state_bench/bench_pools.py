"""Compare Void with hand-built tournaments and workload-specific C++ heads."""
import argparse
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile

from bench_phases import ROOT, build_host, measure


def main(tmp):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rounds', type=int, default=20)
    parser.add_argument('--min-hand-speedup', type=float)
    parser.add_argument('--hand-only', action='store_true',
                        help='time only automatic Void and every applicable C++ control')
    shape = parser.add_mutually_exclusive_group()
    shape.add_argument('--single', action='store_true')
    shape.add_argument('--permuted', action='store_true')
    shape.add_argument('--irregular', action='store_true')
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error('rounds must be positive')
    mac = sys.platform == 'darwin'
    flags = ['-arch','x86_64'] if mac else ['-m64']
    suffix = '.macho' if mac else '.elf'
    compiler = ROOT / 'build/native' / ('voidc-macos' if mac else 'voidc-linux')
    stem = 'queue' if args.single else 'irregular' if args.irregular else 'permuted' if args.permuted else 'pools'
    source = ROOT / 'compiler/state/examples' / (stem+'.void')
    pools = 1 if args.single else 64
    flat = tmp / 'flat.void'
    flat.write_text(source.read_text().replace('tie id','tie id plan flat',1))
    # Independent oracle, without using either the modular inverse or a tree.
    scores = [i*i % 65536 if args.irregular else i*40503 % 65536 if args.permuted else i for i in range(65536)]
    answers = []
    for tick in range(4096):
        if args.single:
            scores[tick] = 65536+tick
            answers.append(tick+1)
            continue
        ids = range(tick % pools,65536,pools)
        scores[min(ids,key=scores.__getitem__)] = 65536+tick
        answers.append(min(ids,key=scores.__getitem__))
    expected = ''.join(f'{i}\n' for i in answers)
    expected += ''.join(f'{i%pools}\n{i}\n{s}\n' for i,s in enumerate(scores))
    expected = expected.encode()
    cpp = tmp / 'queue'
    subprocess.run([os.getenv('CXX','c++'), *flags, '-O3','-std=c++17',
                    ROOT / 'tools/state_bench/queue.cpp','-o',cpp],check=True)
    commands = {'C++ trees':[cpp,'pools'], 'C++ ordered':[cpp,'ordered']}
    if args.single:
        commands = {'C++ trees':[cpp], 'C++ ordered':[cpp,'single']}
    if args.permuted:
        commands = {'C++ trees':[cpp,'permuted'], 'C++ inverse':[cpp,'inverse']}
    if args.irregular:
        commands = {'C++ trees':[cpp,'irregular']}
    for name,flag,path in [('auto',None,source), ('flat',None,flat),
                           ('no initial order','VOID_DISABLE_INITIAL_ORDER',source),
                           ('no fill','VOID_DISABLE_INITIAL_FILL',source),
                           ('no pair','VOID_DISABLE_DUMP_PAIR',source),
                           ('no medium dump','VOID_DISABLE_MEDIUM_DUMP',source),
                           ('no cursor','VOID_DISABLE_DUMP_CURSOR',source),
                           ('no stride','VOID_DISABLE_GROUP_STRIDE',source),
                           ('no cyclic','VOID_DISABLE_CYCLIC_ORDER',source),
                           ('late order','VOID_DISABLE_DENSE_ORDER',source),
                           ('no order','VOID_DISABLE_GROUP_ORDER',source),
                           ('bitmap only','VOID_DISABLE_GROUP_CHUNKS',source),
                           ('no JIT','VOID_DISABLE_TUNE',source),
                           ('probe','VOID_TUNE_TRACE',source),
                           ('fallback probe',('VOID_TUNE_TRACE','VOID_DISABLE_GROUP_STRIDE'),source)]:
        if not args.irregular and name in ('no stride','fallback probe'):
            continue
        if args.hand_only and name not in ('auto','probe','fallback probe'):
            continue
        if args.single and name in ('no cyclic','late order','no order','bitmap only'):
            continue
        host = build_host(tmp,flag) if flag else compiler
        exe = tmp / (name.replace(' ','-')+suffix)
        subprocess.run([host,path,exe],check=True,stdout=subprocess.DEVNULL)
        if name.endswith('probe'):
            run = subprocess.run([exe],capture_output=True,check=True)
            if run.stdout != expected:
                raise SystemExit('diagnostic stream mismatch')
            counters = struct.unpack('<12I4Q4I',run.stderr)
            print('untimed',name,'mode, samples, rounds, winner, uses, misses, rejects',
                  *counters[5:12], 'generated uses',counters[17])
            if name == 'probe':
                if any(counters[4:12]) or counters[17]:
                    raise SystemExit('known lane input unexpectedly used the bitmap search')
            elif counters[5] != 3 or not counters[7] or not counters[9] or counters[11]:
                raise SystemExit('group search did not complete')
        else:
            commands[name] = [exe]
    for name,cmd in commands.items():
        if subprocess.check_output(cmd) != expected:
            raise SystemExit(f'output mismatch: {name}')
    results = measure(commands,args.rounds)
    for name,value in results.items():
        print(f'{name}: {value:.3f} ms, ratio to auto {value/results["auto"]:.3f}x')
    best = min(v for k,v in results.items() if k.startswith('C++'))
    if args.min_hand_speedup is not None and best/results['auto'] < args.min_hand_speedup:
        raise SystemExit('hand-tuned speedup target missed')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
