from pathlib import Path
import random, sys
T=Path(sys.argv[1]).resolve(); G=T/'generated'; G.mkdir(exist_ok=True)
def case(name,src,expected=None,reject=False):
 p=G/(name+'.void');p.write_text(src.strip()+'\n')
 if reject:p.with_suffix('.expect_error').write_text('')
 else:p.with_suffix('.expected').write_text(''.join(str(v)+'\n' for v in expected))
rng=random.Random(271828)
# Signed integer independent oracle; variable and literal operands, nonconstant range.
for op,fun in [('+',lambda a,b:a+b),('-',lambda a,b:a-b),('*',lambda a,b:a*b),('/',lambda a,b:abs(a)//abs(b)*(1 if a*b>=0 else -1)),('%',lambda a,b:a-(abs(a)//abs(b)*(1 if a*b>=0 else -1))*b),('&',lambda a,b:a&b),('|',lambda a,b:a|b),('^',lambda a,b:a^b),('<<',lambda a,b:a<<b),('>>',lambda a,b:a>>b),('<',lambda a,b:int(a<b)),('<=',lambda a,b:int(a<=b)),('==',lambda a,b:int(a==b)),('!=',lambda a,b:int(a!=b)),('>',lambda a,b:int(a>b)),('>=',lambda a,b:int(a>=b))]:
 pairs=[(-7,3),(7,-3),(-7,-3),(0,1),(1,1),(7,7)]+[(rng.randint(-500,500),rng.choice([-13,-7,-3,1,3,7,13])) for _ in range(10)]
 if op in ('<<','>>'): pairs=[(a,abs(b)%12) for a,b in pairs]
 src=['fn calc(a: int, b: int) -> int { return '+f'a {op} b'+' }']; exp=[]
 for a,b in pairs:src.extend([f'print(calc({a}, {b}))',f'print(({a}) {op} ({b}))']);exp.extend([fun(a,b)]*2)
 case('op_'+{'+':'add','-':'sub','*':'mul','/':'div','%':'rem','&':'and','|':'or','^':'xor','<<':'shl','>>':'shr','<':'lt','<=':'le','==':'eq','!=':'ne','>':'gt','>=':'ge'}[op],'\n'.join(src),exp)
for bits in (8,16,32,64):
 for signed in (True,False):
  ty=('i' if signed else 'u')+str(bits); mask=(1<<bits)-1
  vals=[0,1,-1,(1<<(bits-1))-1,1<<(bits-1),mask]
  def wrap(v):
   v&=mask
   return v-(1<<bits) if signed and v>=1<<(bits-1) else v
  src=[f'fn ident(x: {ty}) -> {ty} {{ return x }}']; exp=[]
  for i,v in enumerate(vals):
   src.extend([f'x{i}: {ty} = {v}',f'print(x{i})',f'print(ident(x{i}))']);exp.extend([wrap(v)]*2)
  case('width_'+ty,'\n'.join(src),exp)
case('literal_comments','''// comment with state x(g)
print(0xff)
print(0b101010)
print(0o17)
print('A' as int)
print("x // y")
print("""a
b""")
print(1+2*3)
print((1+2)*3)
''',[255,42,15,65,'x // y','a','b',7,9])
case('shortcircuit_effects','''fn side(x: int) -> int { print(x) return x }
print(0 && side(9))
print(1 || side(8))
print(1 && side(7))
print(0 || side(6))
print(not false)
''',[0,1,7,1,6,1,1])
case('ternary_effects','''fn side(x: int) -> int { print(x) return x }
print(1 ? side(2) : side(3))
print(0 ? side(4) : side(5))
''',[2,2,5,5])
case('loops_empty_reverse_nested','''s: int = 0
for i in 2..2 { s += 99 }
for i in 5..2 { s += 99 }
for i in -2..3 { s += i }
print(s)
for i in 0..3 { for j in 0..3 { if j == 1 { continue } s += 1 } }
print(s)
loop 0 { s += 99 }
print(s)
''',[0,6,6])
case('loop_labels','''n: int = 0
outer: for i in 0..4 { for j in 0..4 { if j == 2 { continue outer } n += 1 } }
print(n)
outer2: for i in 0..4 { for j in 0..4 { if i == 1 && j == 1 { break outer2 } n += 1 } }
print(n)
''',[8,13])
for arity in (0,1,2,3,4,5,6,7,8,9,12):
 args=', '.join(f'a{i}: int' for i in range(arity)); expr=' + '.join(f'a{i}*{i+1}' for i in range(arity)) or '7'
 vals=list(range(1,arity+1)); call=', '.join(map(str,vals))
 case(f'call_arity_{arity}',f'fn calc({args}) -> int {{ return {expr} }}\nprint(calc({call}))\nprint(calc({call})+calc({call}))',[sum(x*x for x in vals) if arity else 7,2*(sum(x*x for x in vals) if arity else 7)])
case('defaults_named','''fn f(a: int, b: int = 2, c: int = 3) -> int { return a*100+b*10+c }
print(f(1))
print(f(1,9))
print(f(c:8,a:1,b:7))
''',[123,193,178])
case('nested_closure','''fn make(n: int) -> fn(int) -> int { return fn(x: int) -> int { return x+n } }
a: fn(int) -> int = make(3)
b: fn(int) -> int = make(8)
print(a(4))
print(b(4))
print(a(b(1)))
''',[7,12,12])
case('generic_two_types','''fn id<T>(x: T) -> T { return x }
print(id(0))
print(id(-2))
print(id("hello"))
struct Box<T> { x: T }
a: Box<int> = Box<int> { x: 7 }
b: Box<string> = Box<string> { x: "yes" }
a.x += 1
b.x = "no"
print(a.x)
print(b.x)
''',[0,-2,'hello',8,'no'])
case('struct_alias_copy','''struct P { x: int, y: int }
impl P { fn add_x(self, a: int) { self.x += a } }
p: P = P { x: 3, y: 4 }
alias: P = p
alias.add_x(4)
q: P = copy(p)
q.x = 100
print(p.x)
print(alias.x)
print(q.x)
print(q.y)
''',[7,7,100,4])
case('union_overlap','''union U { x: int, y: int, s: string }
u: U = U { x: 7 }
print(u.y)
u.y = 8
print(u.x)
v: U = copy(u)
v.x = 9
print(u.y)
print(v.y)
print(sizeof(U))
''',[7,8,8,9,8])
case('enum_all_arms','''enum E { A, B(int), C }
fn f(x: E) -> int { match x { E.A => return 1, E.B(n) => return n, E.C => return 3 } }
print(f(E.A))
print(f(E.B(42)))
print(f(E.C))
''',[1,42,3])
case('lists_empty_growth','''xs: list = list(1)
print(len(xs))
for i in 0..25 { push(xs,i) }
print(len(xs))
print(xs[0])
print(xs[24])
xs[0] = 77
print(xs[0])
print(pop(xs))
print(len(xs))
''',[0,25,0,24,77,24,24])
case('arrays_slice_boundaries','''xs: [int] = [1,2,3,4]
part: [int] = xs[1..3]
print(len(part))
print(part[0])
print(part[1])
acc: int = 0
for i,v in xs { acc += i*10+v }
print(acc)
''',[2,2,3,70])
for k,v,ka,kb,va,vb in [('int','int','1','2','11','22'),('int','string','1','2','"one"','"two"'),('string','int','"x"','"y"','11','22'),('string','string','"x"','"y"','"one"','"two"')]:
 case(f'map_{k}_{v}',f'm: {{{k}: {v}}} = map()\nprint(has(m,{ka}))\nm[{ka}]={va}\nm[{kb}]={vb}\nprint(has(m,{ka}))\nprint(m[{ka}])\nm[{ka}]={vb}\nprint(m[{ka}])\nprint(len(m))',[0,1,va.strip('"'),vb.strip('"'),2])
case('result_payload_propagation','''enum Err { Missing, Denied }
fn get(x: int) -> Result<int,Err> { if x==0 { return err(Err.Missing) } if x<0 { return err(Err.Denied) } return ok(x+1) }
fn twice(x: int) -> Result<int,Err> { y: int = get(x)? return ok(y*2) }
print(is_ok(twice(4)))
print(err_code(twice(0)))
print(err_code(twice(-1)))
a: Result<int,Err> = twice(4)
print(a?)
''',[1,-1,1,10])
case('pointer_alias','''fn swap(a: int,b: int) {
    t: int = *a
    *a = *b
    *b = t
}
x: int=7
y: int=11
swap(&x,&y)
print(x)
print(y)
p: int=&x
*p=99
print(x)
''',[11,7,99])
case('float_conversion','''fn div(a: float,b: float) -> float { return a/b }
print(div(7.5,2.5))
print((-3.75) as int)
print(7 as float)
print(sqrt(16.0))
''',['3.000000',-3,'7.000000','4.000000'])
# State and Query matrix: ties, empty group, updates, delete/reinsert, wrapped versus bare.
state='''state rows(g,id,v,d)
query high = max(v) by g[3] tie id
query low = min(v) by g[3] tie id
'''
body='''put rows[0] = (0,4,7,2)
put rows[1] = (0,1,7,3)
put rows[2] = (1,3,2,1)
print(high(0))
print(low(0))
print(high(2))
each rows.v += d
print(high(0))
rows[1].g = 1
print(high(0))
delete rows[0]
print(high(0))
put rows[0] = (2,9,5,1)
print(high(2))
'''
# Query yields the tie field, not the physical slot or score; empty = 4294967295.
exp=[1,1,4294967295,1,4,4294967295,9]
case('state_top_level',state+body,exp)
case('state_main_wrapper',state+'fn main() -> int {\n'+body+'return 0\n}',exp)
case('state_main_dump',state+'fn main() -> int { put rows[0] = (0,1,2,3) dump rows return 0 }',[0,1,2,3])
for name,source in {
 'missing_annotation':'x = 1\nprint(x)',
 'type_mismatch':'x: int = "x"',
 'const_assignment':'const x: int = 1\nx = 2',
 'reserved_name':'len: int=7',
 'bad_arity':'fn f(x: int) -> int { return x }\nprint(f())',
 'extra_arity':'fn f(x: int) -> int { return x }\nprint(f(1,2))',
 'bad_return':'fn f() -> int { return "x" }',
 'missing_return_type':'fn f() { return 2 }',
 'immutable_array':'x: [int] = [1,2]\nx[0]=8',
 'bad_condition':'if "a" { print(1) }',
 'break_outside':'break',
 'continue_outside':'continue',
 'map_wrong_key':'m: {int: string}=map()\nm["x"]="y"',
 'map_wrong_value':'m: {int: string}=map()\nm[1]=9',
 'division_by_zero':'print(1/0)',
 'modulo_by_zero':'print(1%0)',
 'unknown_variable':'print(no_such_variable)',
 'unknown_call':'print(no_such_function(1))',
 'duplicate_struct_field':'struct P { x: int, x: int }',
 'non_exhaustive_enum':'enum E { A,B }\ne: E=E.A\nmatch e { E.A => print(1) }',
 'state_unknown_field':state+'put rows[0]=(0,1,2,3)\nrows[0].missing=1',
 'state_main_trailing':state+'fn main() -> int { return 0 }\nprint(high(0))',
 'state_main_missing_brace':state+'fn main() -> int { return 0',
 'state_main_bad_arity':state+'fn main(x: int) -> int { return 0 }',
 }.items():case('reject_'+name,source,reject=True)
case("loop_shadow", "i: int=5\nfor i in 0..i { print(i) }\nprint(i)", [0,1,2,3,4,5])
case("match_shadow", "x: int=99\nmatch 7 { x if x>5 => print(x), _ => print(0) }\nprint(x)\nmatch 3 { y => print(y) }\ny: int=42\nprint(y)", [7,99,3,42])
case("closure_shadow", "k: int=5\nfn make_adder(k: int) -> fn(int) -> int { return fn(x: int) -> int { return x+k } }\nadd7: fn(int) -> int=make_adder(7)\nprint(add7(3))\nprint(k)", [10,5])
case("main_toplevel", 'print("before")\nfn main() { print("main") }\nprint("after")', ["before","after","main"])
case("compat_marker_tail", "// @void03\nold=7\n// @end03\nprint(old)", [7])
case("reject_compat_leak", "// @void03\nold=7\n// @end03\nnew=8", reject=True)
case("reject_duplicate_named", "fn f(a: int,b: int=3)->int { return a+b }\nprint(f(a:1,a:2))", reject=True)
print(len(list(G.glob('*.void'))),'generated cases')
