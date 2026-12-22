"""Diagnostic only. The full benchmark still times and verifies the dump."""
import argparse
import hashlib
import os
import statistics
from pathlib import Path
import sys
import subprocess
import tempfile

from bench_phases import ROOT, measure
from bench_shapes import DIGEST, compile_void


def in_process(tmp,host,programs,rounds):
    mac = sys.platform=='darwin'
    flags = ['-arch','x86_64'] if mac else ['-m64']
    objects = []
    for key,program in programs:
        name = 'items' if key=='full' else 'items_'+key
        src = tmp/(key+'.void')
        src.write_text(program.replace('items',name))
        obj = tmp/(key+('.macho.o' if mac else '.elf.o'))
        subprocess.run([host,src,obj],check=True,stdout=subprocess.DEVNULL)
        objects.append(obj)
    exe = tmp/'profile'
    subprocess.run([os.getenv('CXX','c++'),*flags,'-std=c++17','-O3','-DVOID_PROFILE',
                    ROOT/'tools/state_bench/in_process.cpp',*objects,'-o',exe],check=True)
    streams = subprocess.check_output([exe,'verify'])
    full = streams[:956319]
    if hashlib.sha256(full).hexdigest()!=DIGEST:
        raise SystemExit('full output mismatch')
    if streams!=2*(full+b''.join(full.splitlines(keepends=True)[:384])):
        raise SystemExit('unexpected partial output')
    run = subprocess.run([exe,str(rounds)],check=True,stdout=subprocess.DEVNULL,
                         stderr=subprocess.PIPE,text=True)
    records = [line.split() for line in run.stderr.splitlines()]
    if [r[0] for r in records]!=[key for key,_ in programs]:
        raise SystemExit('missing profile record')
    print('in-process diagnostic only, rounds',rounds,'output bytes',len(full))
    for key,*samples in records:
        if len(samples)!=rounds:
            raise SystemExit('invalid sample count')
        print(f'{key} median {statistics.median(map(float,samples)):.6f} ms')
    print('Each variant is compiled separately. Removing loops can disable virtual columns.')


def main(tmp):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--rounds', type=int, default=90)
    parser.add_argument('--in-process',action='store_true')
    args = parser.parse_args()
    if not 1<=args.rounds<=100000:
        parser.error('rounds must be in 1..100000')
    host = ROOT/'build/native'/('voidc-macos' if sys.platform=='darwin' else 'voidc-linux')
    src = (ROOT/'compiler/state/examples/shapes.void').read_text()
    queries,sep,rest = src.partition('dump items')
    if not sep or rest.strip():
        raise SystemExit('terminal dump has changed')
    setup,sep,_ = queries.partition('for epoch in')
    if not sep:
        raise SystemExit('epoch loop has changed')
    empty,sep,_ = setup.partition('for i in')
    if not sep:
        raise SystemExit('initial population has changed')
    programs = [('full',src),('queries',queries),('setup',setup),('empty',empty)]
    if args.in_process:
        return in_process(tmp,host,programs,args.rounds)
    commands = {}
    for key,program in programs:
        path = tmp/(key+'.void')
        path.write_text(program)
        commands[key] = compile_void(host,path,tmp/key)
    answers = {k:subprocess.check_output(v) for k,v in commands.items()}
    if hashlib.sha256(answers['full']).hexdigest()!=DIGEST:
        raise SystemExit('full output mismatch')
    first = answers['full'].splitlines(keepends=True)[:384]
    if answers['queries']!=b''.join(first) or answers['setup'] or answers['empty']:
        raise SystemExit('unexpected partial output')
    print('diagnostic only, rounds',args.rounds,'output bytes',len(answers['full']))
    results = measure(commands,args.rounds)
    for name,value in results.items():
        print(f'{name} median {value:.3f} ms')
    print('Differences include any changes to compiled code and process noise. '
          'Do not subtract them from the performance gate.')


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as directory:
        main(Path(directory))
