import concurrent.futures as cf, subprocess, signal, os, pathlib, json, collections, re, sys
import argparse, tempfile
parser=argparse.ArgumentParser(description="Standalone Void syntax audit (not a mandatory gate)")
parser.add_argument("--suite",choices=("corpus","generated","all"),default="all")
parser.add_argument("--output",help="Parent directory for a new isolated result directory")
parser.add_argument("--jobs",type=int,default=6)
args=parser.parse_args()
R=pathlib.Path(__file__).resolve().parent.parent
parent=pathlib.Path(args.output).expanduser() if args.output else pathlib.Path.home()/".cache"
parent.mkdir(parents=True,exist_ok=True)
T=pathlib.Path(tempfile.mkdtemp(prefix="void-syntax-audit.",dir=parent))
C=R/"scripts/voidc"; OUT=T/"cases"; OUT.mkdir()
print("Result directory:",T,flush=True)
legacy=set((R/'compiler/tests/e2e/legacy-0.3.txt').read_text().splitlines())
# Explicitly excluded from real Unix execution, still in separate PE emulator/platform test.
platform={'90_dll_load.void':'foreign Linux/Windows DLL API','93_desktop_ui.void':'Win UI','standard_pe.void':'Win-only API','115_tls_live.void':'live network opt-in','57_heap_limit.void':'dedicated heap-limit environment'}
# Use virtualized path replacements only for fixture paths, never user files.
paths={'46_read_file.void':['/test.txt','/nope.txt'],'47_write_file.void':['/out.txt'],'94_database.void':['/app.db'],'95_design_examples.void':['/log.txt'],'97_native_toolchain.void':['/demo'],'98_native_voidc_web.void':['/web','/web_out']}
modes=[('a64-opt','arm64',False,False),('a64-O0','arm64',True,False),('x64-opt','x86_64',False,False),('x64-O0','x86_64',True,False),('a64-strict-native','arm64',False,True)]
def run(args,*,cwd,env=None,inp=None,timeout=25):
 with subprocess.Popen([str(a) for a in args],cwd=cwd,env=env,start_new_session=True,stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE) as p:
  try:
   o,e=p.communicate(inp,timeout=timeout)
   return p.returncode,o.decode('utf-8','replace'),e.decode('utf-8','replace')
  except subprocess.TimeoutExpired:
   os.killpg(p.pid,signal.SIGKILL);p.communicate()
   return -999,'','timeout'
def case(item):
 p,mode=item; label,arch,o0,strict=mode
 d=OUT/(p.parent.name+'--'+p.stem)/label;d.mkdir(parents=True,exist_ok=True)
 r={'suite':p.parent.name,'case':p.name,'mode':label}
 if p.name in platform:return dict(r,status='platform_skip',detail=platform[p.name])
 src=p.read_text(); replacements=list(paths.get(p.name,[]))
 replacements+=re.findall(r'"/tmp/(void_[A-Za-z0-9_.-]+)"',src) and ["/tmp/"+x for x in re.findall(r'"/tmp/(void_[A-Za-z0-9_.-]+)"',src)] or []
 for old in sorted(set(replacements),key=len,reverse=True):
  # Match prefix for directory fixtures (e.g. /demo/src/main.void).
  src=src.replace('"'+old,'"'+str(d/old.lstrip('/').replace('tmp/','')))
 if src!=p.read_text():
  source=d/p.name;source.write_text(src)
  if p.name=='46_read_file.void': (d/'test.txt').write_text('hello from a file\n'*3)
  if p.name=='98_native_voidc_web.void': (d/'web').mkdir(); (d/'web_out').mkdir()
  if p.name=='97_native_toolchain.void': (d/'demo/src').mkdir(parents=True); (d/'demo/tests').mkdir()
 else:source=p
 env=dict(os.environ,VOID_NATIVE_LINK_TRACE='1',VOID_STATE_TRACE_BACKEND='1',VOID_ZERO_LEGACY='1' if strict else '0')
 args=[C,'build','--arch='+arch]
 if o0:args+=['--O0']
 if p.name in legacy:args+=['--allow-infer']
 args +=[source,'-o',d/('app.exe' if p.name=='48_argv.void' else 'app')]
 c,co,ce=run(args,cwd=R,env=env,timeout=40)
 (d/'compile.log').write_text(co+'\n'+ce)
 r.update(compile_rc=c,trace=[line for line in ce.splitlines() if 'Native ARM64 linker:' in line or 'State backend:' in line])
 er=p.with_suffix('.expect_error')
 if er.exists():
  want=er.read_text().strip()
  if c==-999 or c<0:return dict(r,status='compiler_fault',detail=(co+ce)[-500:])
  if c==0:return dict(r,status='invalid_accepted',detail=want)
  if want.lower() not in (co+ce).lower():return dict(r,status='diagnostic_mismatch',detail=(co+ce)[-450:],expected=want)
  return dict(r,status='pass_reject')
 if c!=0:return dict(r,status='native_coverage_gap' if strict else ('compile_timeout' if c==-999 else 'compile_fail'),detail=(co+ce)[-500:])
 inp=p.with_suffix('.stdin'); inp=inp.read_bytes() if inp.exists() else b''
 exe=d/('app.exe' if p.name=='48_argv.void' else 'app')
 cmd=['./'+exe.name]
 if p.name in ('48_argv.void','102_copy_args.void'):cmd+=['alpha','beta','gamma']
 rc,o,e=run(cmd,cwd=d,env=env,inp=inp,timeout=10)
 (d/'runtime.log').write_text(o+'\n'+e)
 expected=p.with_suffix('.expected').read_text() if p.with_suffix('.expected').exists() else ''
 if p.name=='48_argv.void':o=o.replace('./app.exe','app.exe')
 r.update(run_rc=rc)
 if rc==-999:return dict(r,status='known_slow_O0' if o0 and p.name in {'67_memo_effects.void','72_affine.void'} else 'runtime_timeout',detail=e)
 # The two intentionally trapping index fixtures use output + nonzero exit.
 if o==expected and (rc==0 or p.name in {'e09_array_negative.void','e10_array_oob.void'}):return dict(r,status='pass')
 return dict(r,status='runtime_mismatch',detail=e[-240:],expected=expected[-400:],actual=o[-400:])
fixtures=[]
if args.suite in ("corpus","all"):
 fixtures=sorted((R/"compiler/tests/e2e").glob("*.void"))+[p for p in sorted((R/"examples/syntax").glob("*.void")) if p.with_suffix(".expected").exists()]
if args.suite in ("generated","all"):
 subprocess.run([sys.executable,str(R/"tools/syntax_matrix_cases.py"),str(T)],check=True)
 fixtures+=sorted((T/"generated").glob("*.void"))
items=[(p,m) for p in fixtures for m in modes]
results=[]
with cf.ThreadPoolExecutor(max_workers=args.jobs) as ex:
 for i,fu in enumerate(cf.as_completed([ex.submit(case,it) for it in items]),1):
  try:r=fu.result()
  except Exception as e:r={'status':'harness_error','detail':repr(e)}
  results.append(r)
  if i%50==0: print(i,'/',len(items),collections.Counter(x['status'] for x in results),flush=True)
  if i%25==0: (T/'results.json').write_text(json.dumps(results,indent=2))
(T/'results.json').write_text(json.dumps(results,indent=2))
for m in modes:print(m[0],collections.Counter(x['status'] for x in results if x.get('mode')==m[0]))
print('Total',len(results),collections.Counter(x['status'] for x in results))

# Report exact status categories; this is an optional audit command, not a CI gate.
