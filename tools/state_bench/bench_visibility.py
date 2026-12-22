"""Check opaque fragment visibility against a scalar oracle and two C++ kernels."""
import argparse
import hashlib
import os
from pathlib import Path
from statistics import median
import struct
import subprocess as sp
import tempfile

from bench_phases import build_host, ROOT
from bench_phases2 import HOST, MAC, compare


def main(tmp):
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--rounds',type=int,default=100)
    ap.add_argument('--seed',type=int,default=20261213)
    ap.add_argument('--gate',action='store_true')
    args=ap.parse_args()
    if not 1<=args.rounds<=10000 or not 0<args.seed<2**32:
        ap.error('invalid rounds or seed')
    program=(ROOT/'compiler/state/examples/visibility.void').read_text()
    objs=[]
    for name,host in [('fragments',HOST),('material',build_host(tmp,'VOID_DISABLE_STREAM_FOLD'))]:
        src=tmp/(name+'.void')
        src.write_text(program.replace('fragments',name))
        obj=src.with_suffix('.macho.o' if MAC else '.elf.o')
        sp.run([host,src,obj],check=True,stdout=sp.DEVNULL)
        objs.append(obj)
    exe=tmp/'visibility'
    flags=['-arch','x86_64'] if MAC else ['-m64']
    sp.run([os.getenv('CXX','c++'),*flags,'-O3','-std=c++17',
            ROOT/'tools/state_bench/visibility.cpp',*objs,'-o',exe],check=True)
    ok=True
    for n in [0,16,128,384]:
        tail=[str(n),str(args.seed),str(args.rounds)]
        trace=sp.check_output([exe,'trace',*tail])
        count,=struct.unpack_from('<I',trace)
        if len(trace)!=4+12*count:
            raise SystemExit('trace size mismatch')
        keys=[(2**32-1,2**32-1)]*2048
        for pixel,z,index in struct.iter_unpack('<III',trace[4:]):
            keys[pixel]=min(keys[pixel],(z,index))
        expected=''.join(f'{idx}\n' for _,idx in keys).encode()
        if sp.check_output([exe,'verify',*tail])!=6*expected:
            raise SystemExit('visibility output mismatch')
        print(f'triangles {n} fragments {count} SHA256 {hashlib.sha256(expected).hexdigest()}')
        run=sp.run([exe,'time',*tail],stdout=sp.DEVNULL,stderr=sp.PIPE,text=True,check=True)
        data={k:[] for k in ('branch','select','unroll','Void','material','reuse')}
        for line in run.stderr.splitlines():
            name,value=line.split()
            data[name].append(float(value))
        if any(len(v)!=args.rounds for v in data.values()):
            raise SystemExit('missing timing sample')
        if n==0:
            fixed={k:median(v) for k,v in data.items()}
            print('empty trace ms',fixed)
            continue
        for k,v in data.items():
            print(f'{k}: {median(v):.6f} ms F={fixed[k]:.6f} f={1-fixed[k]/median(v):.3f}',end=' ')
            if k!='Void':
                compare(v,data['Void'])
            else:
                print()
        for k in ('branch','select','unroll'):
            print(k+'/reuse',end=' ')
            compare(data[k],data['reuse'])
        ok &= min(median(data[k]) for k in ('branch','select','unroll'))>=10*median(data['Void'])
    if args.gate and not ok:
        raise SystemExit('visibility hand-tuned target missed')


if __name__=='__main__':
    with tempfile.TemporaryDirectory() as path:
        main(Path(path))
