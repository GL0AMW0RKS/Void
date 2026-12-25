import pathlib,subprocess,json,sys,tempfile
R=pathlib.Path(__file__).resolve().parent.parent; C=R/'scripts/voidc'
T=pathlib.Path(tempfile.mkdtemp(prefix='void-web-syntax-'))
cases={
 'method':('''component App {
 state count = 0
 fn bump(step: int) -> int { count += step return count }
 template { <button @click={bump(3)}>Count: {count}</button> }
}
mount(App,"#app")''','Count: 0','Count: 3','click',None),
 'loop':('''component App {
 state items = [1,2,3]
 template { <ul v-for="item in items"><li>{item}</li></ul> }
}
mount(App,"#app")''','data-vfor-',None,None,None),
 'input':('''component App {
 state text = "before"
 template { <input v-model="text"><p>{text}</p> }
}
mount(App,"#app")''','before','after','input','after'),
 'if':('''component App {
 state visible = false
 template { <p v-if="visible">Hidden</p><button @click={visible = true}>Toggle</button> }
}
mount(App,"#app")''','Hidden',None,'click',None),
 'async_method':('''component App {
 state group = 1
 state total = 0
 fn fetch_count() -> int {
    fetch("/top/" + (group as string)).then(fn(res: int) -> int { total = res return 0 })
    return 0
 }
 template { <button @click={fetch_count()}>Count: {total}</button> }
}
mount(App,"#app")''','Count: 0','Count: 9','click',None),
 'conditional_return_false':('''component App {
 state count = 0
 fn choose(flag: int) -> int { if ((flag)) return 3 return 7 }
 template { <button @click={count = choose(0)}>Count: {count}</button> }
}
mount(App,"#app")''','Count: 0','Count: 7','click',None),
 'conditional_return_true':('''component App {
 state count = 0
 fn choose(flag: int) -> int { if ((flag)) return 3 return 7 }
 template { <button @click={count = choose(1)}>Count: {count}</button> }
}
mount(App,"#app")''','Count: 0','Count: 3','click',None),
 'brace_string':('''component App {
 state text = "}"
 template { <p>{text}</p> }
}
mount(App,"#app")''','> }<'.replace(' ',''),None,None,None),
}
shim=r'''
const fs=require("fs"),vm=require("vm");
(async()=>{
const [file, initial, after, event, value, which] = process.argv.slice(2);
const elements=[];
const root={innerHTML:"", querySelectorAll(sel){ let row={sel,innerHTML:which==="loop"?"<li>{item}</li>":"",style:{},hidden:false,listeners:[],addEventListener(ev,cb){this.listeners.push([ev,cb]);},setAttribute(k,v){if(k==="hidden")this.hidden=true;}};elements.push(row);return [row]; },querySelector(){return null;}};
const ctx={document:{querySelector:()=>root},console,fetch:(url)=>{if(url!=="/top/1") throw Error("unexpected url "+url);return Promise.resolve(9)}};
vm.createContext(ctx);vm.runInContext(fs.readFileSync(file,"utf8"),ctx);
if(!root.innerHTML.includes(initial))throw Error("initial mismatch "+root.innerHTML);
if(which==="loop"&&!elements.some(x=>x.innerHTML==="<li>1</li><li>2</li><li>3</li>"))throw Error("v-for rows not rendered");
if(which==="if"&&!elements.some(x=>x.hidden))throw Error("hidden not applied");
if(event!=="none"){let pair=elements.flatMap(x=>x.listeners).find(x=>x[0]===event);if(!pair)throw Error("no event");pair[1]({target:{value}});}
await Promise.resolve(); await Promise.resolve();
if(after!=="none"&&!root.innerHTML.includes(after))throw Error("after mismatch "+root.innerHTML);
console.log("PASS");
})().catch(e=>{console.error(e);process.exit(1)});
'''
(T/'shim.js').write_text(shim)
failed=0
for name,(src,init,after,event,value) in cases.items():
 d=T/name;d.mkdir(exist_ok=True);f=d/'app.void';f.write_text(src)
 r=subprocess.run([str(C),'build','--target=web',str(f),'-o',str(d/'dist')],capture_output=True,text=True,timeout=35)
 if r.returncode: print(name,'COMPILE_FAIL',r.stderr[-300:]);failed+=1;continue
 r=subprocess.run(['node',str(T/'shim.js'),str(d/'dist/app.js'),init,after or 'none',event or 'none',value or '',name],capture_output=True,text=True,timeout=8)
 print(name,'PASS' if r.returncode==0 else 'RUNTIME_FAIL',r.stderr.splitlines()[0:5],flush=True)
 failed+=bool(r.returncode)
print(f'{len(cases)-failed}/{len(cases)} passed')
sys.exit(bool(failed))
