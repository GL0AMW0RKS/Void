"""Exercise the Linux compiler and its emitted ELF using the repository's Unicorn test dependency."""
import io
from pathlib import Path
import struct

from unicorn import Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_INSN
from unicorn.x86_const import (
    UC_X86_INS_SYSCALL, UC_X86_REG_RAX, UC_X86_REG_RDI, UC_X86_REG_RSI,
    UC_X86_REG_RDX, UC_X86_REG_RSP, UC_X86_REG_R15,
)

ROOT = Path(__file__).resolve().parents[2]


def execute(image, args, files, plans=None, tuning=None, deny=None, group_mode=None, scatter=None):
    if image[:6] != b'\x7fELF\x02\x01':
        raise ValueError('expected little-endian ELF64')
    cpu = Uc(UC_ARCH_X86, UC_MODE_64)
    entry, phoff = struct.unpack_from('<QQ', image, 24)
    stride, count = struct.unpack_from('<HH', image, 54)
    for i in range(count):
        kind, flags, off, va, _, size, mem, _ = struct.unpack_from('<II6Q', image, phoff + i * stride)
        if kind != 1 or not mem:
            continue
        page = va & ~4095
        prot = (flags >> 2) | (flags & 2) | (flags & 1) << 2
        cpu.mem_map(page, ((va + mem + 4095) & ~4095) - page, prot)
        if size:
            cpu.mem_write(va, image[off:off+size])
    base = 0x7f000000
    cpu.mem_map(base, 1 << 20)
    stack = base + 0x80000
    ptr = stack + 4096
    words = [len(args)]
    for arg in args:
        data = arg.encode() + b'\0'
        cpu.mem_write(ptr, data)
        words.append(ptr)
        ptr += len(data)
    words.extend([0, 0, 0, 0])
    cpu.mem_write(stack, struct.pack('<' + 'Q' * len(words), *words))
    cpu.reg_write(UC_X86_REG_RSP, stack)
    fds = {1: io.BytesIO(), 2: io.BytesIO()}
    exit_code = None
    jit_page = 0x60000000
    protection = 0

    def syscall(cpu, _):
        nonlocal exit_code, protection
        op, a, b, c = (cpu.reg_read(reg) for reg in
                       (UC_X86_REG_RAX, UC_X86_REG_RDI, UC_X86_REG_RSI, UC_X86_REG_RDX))
        if op == 60:
            exit_code = a & 255
            cpu.emu_stop()
            return
        if op == 9:
            assert (a,b,c) == (0,4096,3) and protection == 0
            result = -12
            if deny != 'map':
                cpu.mem_map(jit_page,b,c)
                protection = c
                result = jit_page
        elif op == 10:
            assert (a,b,c) == (jit_page,4096,5) and protection == 3
            result = -13
            if deny != 'seal':
                cpu.mem_protect(a,b,c)
                protection = c
                result = 0
        elif op == 11:
            assert (a,b) == (jit_page,4096) and protection == 3
            cpu.mem_unmap(a,b)
            protection = result = 0
        elif op == 2:
            name = bytes(cpu.mem_read(a, 256)).split(b'\0', 1)[0].decode()
            if b & 64:
                files[name] = io.BytesIO()
            result = max(fds) + 1 if name in files else -2
            if result >= 0:
                fds[result] = files[name]
                fds[result].seek(0)
        elif op == 0:
            data = fds[a].read(c)
            if data:
                cpu.mem_write(b, data)
            result = len(data)
        elif op == 1:
            result = fds[a].write(cpu.mem_read(b, c))
        elif op == 3:
            del fds[a]
            result = 0
        elif op == 5:
            cpu.mem_write(b + 48, struct.pack('<Q', len(fds[a].getvalue())))
            result = 0
        elif op == 90:
            result = 0
        else:
            raise ValueError(f'unexpected Linux syscall {op}')
        cpu.reg_write(UC_X86_REG_RAX, result & ((1 << 64) - 1))

    cpu.hook_add(UC_HOOK_INSN, syscall, None, 1, 0, UC_X86_INS_SYSCALL)
    cpu.emu_start(entry, 0, count=500_000_000)
    if exit_code is None:
        raise RuntimeError('instruction budget exhausted')
    if tuning is not None or group_mode is not None or scatter is not None:
        arena = cpu.reg_read(UC_X86_REG_R15)
        # NS_STEPS follows the liveness, column and per-query index arrays.
        start = arena + ((576 + 624*8 + 131072*65 + 8*4096*8 + 64 + 7) & ~7)
    if scatter is not None:
        scatter.append(struct.unpack('<I',cpu.mem_read(start+124,4))[0])
    if group_mode is not None:
        group_mode.append(struct.unpack('<I',cpu.mem_read(start+128+8+65536,4))[0])
    if tuning is not None:
        tuning.extend(struct.unpack('<12I',cpu.mem_read(start,48)))
        assert protection == (0 if deny or tuning[5] == 0 else 5), (tuning,protection)
    if plans is not None:
        # State programs keep the arena in r15 through the final flush.
        arena = cpu.reg_read(UC_X86_REG_R15)
        plans.extend(struct.unpack('<III', cpu.mem_read(arena+528,12)))
    return exit_code, fds[1].getvalue()


if __name__ == '__main__':
    compiler = (ROOT / 'build/native/voidc-linux').read_bytes()
    for source, expected_status, expected_out in [
        ('examples/mixed/exit.void', 42, b'42\n'),
        ('compiler/state/examples/ratings.void', 0, b'1\n4\n5\n4\n2\n5\n'),
    ]:
        files = {'input.void': io.BytesIO((ROOT / source).read_bytes())}
        status, log = execute(compiler, ['voidc', 'input.void', 'out.elf'], files)
        assert status == 0, log
        actual = execute(files['out.elf'].getvalue(), ['out.elf'], {})
        assert actual == (expected_status, expected_out), actual
        print('ok', source)

    # Probe quotient transitions and both ends of the u32 domain in emitted code.
    divisors = [1, 2, 3, 5, 7, 9, 31, 1000, 65537, 2147483649, 4294967295]
    limit = (1 << 32) - 1
    cases = [(n, d) for d in divisors for n in sorted({
        0, 1, d-1, d, min(d+1, limit), (limit//d)*d-1, (limit//d)*d, limit,
    })]
    program = 'state rows(group,score,id)\nquery low = min(score) by group[1] tie id\n'
    program += ''.join(f'print({n} % {d})\n' for n, d in cases)
    files = {'mod.void': io.BytesIO(program.encode())}
    status, log = execute(compiler, ['voidc', 'mod.void', 'mod.elf'], files)
    assert status == 0, log
    expected = ''.join(f'{n % d}\n' for n, d in cases).encode()
    assert execute(files['mod.elf'].getvalue(), ['mod.elf'], {}) == (0, expected)
    print(f'ok {len(cases)} u32 remainder boundaries')

    # Probe each triplet boundary plus a full output buffer crossing with
    # the widest legal row, including a short field after a ten-digit field.
    fields = ['g', 'rank', 'id'] + [f'v{i}' for i in range(13)]
    row = [0, 4294967295, 42, 0, 9, 10, 99, 100, 999, 1000, 999999,
           1000000, 999999999, 1000000000, 4294967295, 1]
    program = f"state rows({','.join(fields)})\nquery best = max(rank) by g[2] tie id\n"
    program += f"for i in 0..2000 {{\n put rows[i] = ({','.join(map(str, row))})\n}}\n"
    program += "print(best(0))\nprint(best(1))\ndump rows\n"
    files = {'rows.void': io.BytesIO(program.encode())}
    status, log = execute(compiler, ['voidc', 'rows.void', 'rows.elf'], files)
    assert status == 0, log
    expected = b'42\n4294967295\n' + (''.join(f'{v}\n' for v in row).encode() * 2000)
    assert execute(files['rows.elf'].getvalue(), ['rows.elf'], {}) == (0, expected)
    print('ok max query and 16-field dump across buffer flushes')

    # A later write widens a column for every row. Empty queries, wrapped
    # arithmetic and bulk motion all require the full-width formatting path.
    program = """state r(g,score,id,value,speed)
query low = min(score) by g[2] tie id
put r[0] = (0,1,5,9,2)
put r[1] = (0,9,6,1,1)
r[0].score = low(1)
r[1].score = 3 - 4
each r.value += speed
dump r
"""
    files = {'wide.void': io.BytesIO(program.encode())}
    status, log = execute(compiler, ['voidc', 'wide.void', 'wide.elf'], files)
    assert status == 0, log
    expected = b'0\n4294967295\n5\n11\n2\n0\n4294967295\n6\n2\n1\n'
    assert execute(files['wide.elf'].getvalue(), ['wide.elf'], {}) == (0, expected)
    print('ok field range widening')

    def run_source(source, plans=None, **kwargs):
        files = {'test.void': io.BytesIO(source.encode())}
        status, log = execute(compiler, ['voidc', 'test.void', 'test.elf'], files)
        assert status == 0, log
        return execute(files['test.elf'].getvalue(), ['test.elf'], {}, plans, **kwargs)

    drift = ROOT/'compiler/tests/e2e/state_drift.void'
    assert run_source(drift.read_text()) == (0,drift.with_suffix('.expected').read_bytes())
    print('ok modular extrema, tail deletion, writeback and changed increment')

    from state_object import check_object
    # A second shape makes the active JIT pointer an interior address.
    module = b"""state rows(g,id,s)
query head = min(s) by g[1] tie id plan flat
for i in 0..16384 { put rows[i] = (0,i+13,i) }
each rows.s += s
print(head(0))
rows[0].id = 2
each rows.s += s
for i in 0..100 { print(head(0)) }
"""
    virtual = b"""state rows(g,id,s,d)
query head = min(s) by g[1] tie id
for i in 0..2049 { put rows[i] = (0,i+5,i*7+3,2+i) }
rows[0].id = 0
for i in 0..2 { each rows.s += d print(head(0)) }
dump rows
"""
    complete = b'0\n0\n'+''.join(
        f'0\n{i+5 if i else 0}\n{9*i+7}\n{i+2}\n' for i in range(2049)).encode()
    for src,expected,flags in [
            (virtual,complete,dict(virtual=(0,1,2,3))),
            (module,b'13\n'+b'2\n'*100,dict(jit=True)),
            (module+b'for n in 0..4 { delete rows[99999] }\n',b'',dict(jit=True,invalid=True))]:
        files = {'test.void':io.BytesIO(src)}
        status,log = execute(compiler,['voidc','test.void','test.elf.o'],files)
        assert status==0, log
        check_object(files['test.elf.o'].getvalue(),'rows',expected,**flags)
    print('ok state ELF objects, ABI, short writes, nested unwind and mapping cleanup')

    # Real streamed operations with duplicated slots, full and incremental
    # repairs, empty batches, partial final blocks and failed input reads.
    module=(ROOT/'compiler/state/examples/phases2.void').read_text().replace('65536','1025')
    scores=[i*2654435761 & 0xffffffff for i in range(1025)]
    counts=[0,0,1,15,16,17,511,512,513,0,0,64,65]
    words=[len(counts)]
    answers=[]
    for tick,count in enumerate(counts):
        words.append(count)
        for j in range(count):
            slot=(j*129)%1025 if tick%2 else 1024-j%5
            score=(tick*7+j)%31
            words.extend((slot,score))
            scores[slot]=score
        winner=min(range(1025),key=scores.__getitem__)
        answers.append(winner)
        scores[winner]=0xffffffff-tick
        words.append(scores[winner])
    for i,s in enumerate(scores):
        answers.extend((0,i,s))
    expected=''.join(f'{x}\n' for x in answers).encode()
    for plan in ('',' plan blocks',' plan flat'):
        src=module.replace('tie id','tie id'+plan).encode()
        files={'test.void':io.BytesIO(src)}
        status,log=execute(compiler,['voidc','test.void','test.elf.o'],files)
        assert status==0,log
        obj=files['test.elf.o'].getvalue()
        check_object(obj,'jobs',expected,words=words)
        if not plan:
            for bad in ([],[1,1,2],[1,1,1025,2,3],words[:-1],
                        [1,512]+[0,1]*511+[1025,0,3]):
                check_object(obj,'jobs',b'',words=bad,invalid=True)
            for out in ('test.elf','test.macho','test.exe'):
                files={'test.void':io.BytesIO(src)}
                assert execute(compiler,['voidc','test.void',out],files)[0]!=0
    print('ok input slices, ordered writes, winner feedback, truncated data and invalid slots')

    # Grouped fold, arbitrary field order and direction. All three
    # columns are forbidden destinations in the optimized program.
    fold="""state offers(cost,key,region)
query pick = max(cost) by region[4] tie key
print(pick(0))
for row in 0..input() { put offers[row] = (input(),input(),input()) }
for g in 0..4 { print(pick(g)) }
print(input())
"""
    data=[(4,7,2),(0,0,1),(4,3,2),(1,5,3),(2,6,3),(0xffffffff,11,0),(2,9,3)]
    def compile_feed(src):
        files={'test.void':io.BytesIO(src.encode())}
        status,log=execute(compiler,['voidc','test.void','test.elf.o'],files)
        assert status==0,log
        return files['test.elf.o'].getvalue()
    obj=compile_feed(fold)
    for n in range(len(data)+1):
        keys=[(0xffffffff,0xffffffff)]*4
        words=[n]
        for cost,key,region in data[:n]:
            keys[region]=min(keys[region],(0xffffffff-cost,key))
            words.extend((cost,key,region))
        expected=b'4294967295\n'+''.join(f'{key}\n' for _,key in keys).encode()+b'100\n'
        check_object(obj,'offers',expected,words=words+[100],virtual=(0,1,2))
    for bad in ([1,1,0,4,0],[1,2,0xffffffff,0,0],[1,1,2],[131073],[0]):
        check_object(obj,'offers',b'',words=bad,invalid=True)
    # A terminal dump, point mutation or non-counter slot requires physical rows.
    for src,tail in [(fold+'dump offers\n',b'1\n8\n0\n'),
                     (fold+'offers[0].key = 7 print(pick(0))\n',b'7\n'),
                     (fold.replace('offers[row]','offers[0]')+'dump offers\n',b'1\n8\n0\n')]:
        check_object(compile_feed(src),'offers',b'4294967295\n8\n4294967295\n4294967295\n4294967295\n3\n'+tail,
                     words=[1,1,8,0,3])
    print('ok streamed grouped reduction, tails, pre-read, tie order, invalid records and materialization')

    # Compare a simple recomputation oracle to every plan across block boundaries.
    import random
    rng = random.Random(450)
    rows = {}
    operations = []
    answers = []
    for step in range(320):
        slot = rng.choice([0, 1, 255, 256, 257, 511, 512, 773])
        score = rng.randrange(8)
        if step % 19 == 0:
            operations.append('each r.score += id')
            rows = {k: v+k for k, v in rows.items()}
        elif slot in rows and step % 3 == 0:
            operations.append(f'delete r[{slot}]')
            del rows[slot]
        elif slot in rows:
            operations.append(f'r[{slot}].score = {score}')
            rows[slot] = score
        else:
            operations.append(f'put r[{slot}] = (0,{score},{slot})')
            rows[slot] = score
        if step % 2:
            operations.extend(['print(lo(0))', 'print(hi(0))'])
            for sign in [1, -1]:
                answers.append(min(((sign*v, k) for k, v in rows.items()), default=(0, limit))[1])
    expected = ''.join(f'{v}\n' for v in answers).encode()
    for plan in ['', ' plan flat', ' plan blocks']:
        source = ('state r(g,score,id)\nquery lo = min(score) by g[1] tie id' + plan +
                  '\nquery hi = max(score) by g[1] tie id' + plan + '\n' + '\n'.join(operations))
        assert run_source(source) == (0, expected), plan
    print('ok flat, blocks and automatic plans against full recomputation')

    prefix = """state r(g,score,id)
query lo = min(score) by g[8] tie id
seed 941
for i in 0..8 {
    put r[i] = (i,2,i)
}
delete r[2]
"""
    for expression in ['lo(rand() % 8)', 'lo(rand() % 8) + 1', 'lo(rand() % 7)']:
        body = f'print({expression})'
        batches = prefix + f'batch 0 {body}\nbatch 1251 {body}\nprint(rand())'
        scalar = prefix + 'for j in 0..1251 {\n' + body + '\n}\nprint(rand())'
        result = run_source(scalar)
        assert result[0] == 0 and run_source(batches) == result
    print('ok ordered batch, dirty index, RNG boundaries and scalar fallback')

    # Exhaust the weak orderings of three scores, followed by each possible
    # replacement score and a delete. Exercise actual emitted code for both plans.
    template = """state rows(g,score,id,payload)
query win = min(score) by g[1] tie id PLAN
for a in 0..3 {
    for b in 0..3 {
        for c in 0..3 {
            for d in 0..3 {
                put rows[0] = (0,a,2,0)
                put rows[128] = (0,b,1,0)
                put rows[256] = (0,c,0,0)
                print(win(0))
                rows[128].payload = 7
                rows[128].score = d
                print(win(0))
                delete rows[256]
                print(win(0))
            }
        }
    }
}
dump rows
"""
    from itertools import product
    answers = []
    for a, b, c, d in product(range(3), repeat=4):
        answers.extend([min((a, 2), (b, 1), (c, 0))[1],
                        min((a, 2), (d, 1), (c, 0))[1], min((a, 2), (d, 1))[1]])
    answers.extend([0, 2, 2, 0, 0, 2, 1, 7])
    expected = ''.join(f'{v}\n' for v in answers).encode()
    for plan in ['plan blocks', 'plan flat']:
        assert run_source(template.replace('PLAN', plan)) == (0, expected)
    assert run_source(template.replace('PLAN', '') + '\n') == (0, expected)
    assert run_source('state rows(g,s,id,p)\nquery q = min(s) by g[1] tie id\nrows[1].p = 3\n')[0] == 1
    print('ok bounded score transitions and observable payload errors')

    # Compare the generated recurrence module with an independent scalar oracle.
    functions = (ROOT / 'examples/mixed/recurrence.void').read_text()
    functions += """
fn again(n: int) -> int {
    if n < 2 { return n }
    return again(n-2) + again(n-1)
}
fn shifted(n: int) -> int {
    if n < 2 { return n }
    return shifted(n-1) + shifted(n-2) + 1
}
fn main() -> int {
    for i in 0..1025 {
        print(paths(i))
        print(again(i))
        print(weighted(i))
    }
    print(shifted(70))
    print(paths(0-3))
    return 0
}
"""
    def signed(value):
        return (value + (1 << 63)) % (1 << 64) - (1 << 63)

    a, b, c, d = 0, 1, 3, 3
    answers = []
    for _ in range(1025):
        answers.extend([a, a, c])
        a, b = b, signed(a+b)
        c, d = d, signed(5*d-2*c)
    answers.extend([498454011879263, -3])
    expected = ''.join(f'{v}\n' for v in answers).encode()
    assert run_source(functions) == (0, expected)
    print('ok recurrence lowering, shared table, collisions and signed wraparound')

    # Independent matrix multiplication, including full-width signed bounds.
    def matrix_roll(n, a=13, b=5, c=-7, seed=17):
        def product(left,right):
            return [[signed(sum(x*y for x,y in zip(row,col)))
                     for col in zip(*right)] for row in left]
        m = [[a,b,c],[0,1,1],[0,0,1]]
        v = [[seed],[0],[1]]
        while n > 0:
            if n & 1:
                v = product(m,v)
            m = product(m,m)
            n >>= 1
        return v[0][0]

    affine = (ROOT / 'examples/mixed/affine.void').read_text()
    affine += """
fn negative(n: int) -> int {
    v: int = 17
    for k in 0..n { v = 3 * (k - v * 2) - (k + 8) }
    return v
}
fn reduced(n: int) -> int {
    v: int = 17
    for k in 0..n { v = (v - v) * 9 + k * 3 }
    return v
}
fn nonlinear(n: int) -> int {
    v: int = 2
    for k in 0..n { v = v * v + k }
    return v
}
fn jumping(n: int) -> int {
    result: int = 0
    for k in 0..n { result = result + wrapped(1000000000 - k * 13) }
    return result
}
fn main() -> int {
"""
    answers = []
    for n in [-13,0,1,2,3,8,37,65,321,2**32+3,2**62,2**63-1]:
        arg = str(n) if n >= 0 else f'0{n}'
        for name in ('roll','tagged','wrapped','series','replace','negative','reduced'):
            affine += f'print({name}({arg}))\n'
        count = max(n,0)
        result = matrix_roll(n)
        if n < 1000:
            v = 17
            for i in range(count):
                v = signed(13*v+5*i-7)
            assert result == v
        answers.extend([result,signed(result+23),signed(result+27),
                        signed(9+3*count*(count-1)//2-15*count),
                        signed(9*(count-1)-3) if count else 101,
                        matrix_roll(n,-6,2,-8),signed((count-1)*3) if count else 17])
    affine += 'print(nonlinear(7))\nprint(jumping(35))\nreturn 0\n}\n'
    v = 2
    for i in range(7):
        v = signed(v*v+i)
    answers.extend([v,signed(sum(matrix_roll(1000000000-i*13)+27 for i in range(35)))])
    expected = ''.join(f'{v}\n' for v in answers).encode()
    actual = run_source(affine)
    assert actual == (0,expected), (actual,expected)
    print('ok affine folds, signed limits, nested wrappers and descending calls')

    # Exhaust the table budget. The ninth independent root and its wrapper
    # must still execute normally. A dependent transition cannot be skipped.
    roots = ''
    checks = ''
    answers = []
    for i in range(9):
        roots += f"""
fn root{i}(n: int) -> int {{
    v: int = {3+i}
    for k in 0..n {{ v = {i+2} * (v - 3*k) + 17 }}
    return v
}}
fn plus{i}(n: int) -> int => root{i}(n) + 9
"""
        n = 83 if i == 8 else (1<<62)+257
        checks += f'print(plus{i}({n}))\n'
        answers.append(signed(matrix_roll(n,i+2,-3*(i+2),17,3+i)+9))
    assert run_source(roots+'fn main() -> int {\n'+checks+'return 0\n}\n') == (
        0, ''.join(f'{v}\n' for v in answers).encode())
    print('ok wide and compact affine tables, shared wrappers and budget fallback')

    # Signed truncation, including INT_MIN. Probe near the last multiple
    # representable for each divisor, where a rounded reciprocal can fail.
    limit = (1 << 63) - 1
    divisors = [2, 3, 5, 7, 9, 31, 255, 256, 257, 65537, 100003,
                2**31+1, 2**32-1, 2**48+3, 2**62-1, 2**62, 2**62+1, limit]
    values = {-limit-1, -limit, 0, limit}
    for d in divisors:
        for x in [d, limit//d*d]:
            for delta in [-1, 0, 1]:
                if x+delta <= limit:
                    values.update([x+delta, -x-delta])
    program = 'fn probe(x: int) {\n'
    for d in divisors:
        program += f'print(x / {d})\nprint(x % {d})\n'
    program += '}\nfn main() -> int {\n'
    answers = []
    for x in sorted(values):
        literal = '0-9223372036854775807-1' if x == -limit-1 else f'0{x}' if x < 0 else str(x)
        program += f'probe({literal})\n'
        for d in divisors:
            q = abs(x)//d * (-1 if x < 0 else 1)
            answers.extend([q, x-q*d])
    program += 'return 0\n}\n'
    expected = ''.join(f'{v}\n' for v in answers).encode()
    assert run_source(program) == (0, expected)
    print('ok', len(answers)//2, 'signed division and remainder pairs')

    functions = (ROOT / 'examples/mixed/incremental.void').read_text()
    functions += """
fn dependent(n: int) -> int {
    v: int = 1
    for j in 0..n { v = v + n }
    return v
}
fn check(n: int) -> int {
    acc: int = 0
    for i in 0..n {
        acc = acc * 13 + transform(i % 17 - 3)
    }
    return acc
}
fn check_bound(n: int) -> int {
    acc: int = 0
    for i in 0..n {
        acc = acc * 13 + dependent(i % 17)
    }
    return acc
}
fn main() -> int {
    print(sample(2003,100))
    print(sample(25,1))
    print(sample(22,0-3))
    print(sample(5,0-9223372036854775807-1))
    print(sample(0,0))
    print(sample(0-1,0))
    print(check(90))
    print(check_bound(90))
    return 0
}
"""
    def transform(n):
        v = 1
        for j in range(n):
            v = (v * 13 + j) % 100003
        return v + 7

    answers = [sum(transform(2000+i//100) for i in range(2003))]
    answers.extend([sum(transform(2000+i) for i in range(25)),
                    sum(transform(2000-i//3) for i in range(22)),
                    5*transform(2000), 0, 0])
    a = b = 0
    for i in range(90):
        a = signed(a*13 + transform(i%17-3))
        b = signed(b*13 + 1+(i%17)**2)
    answers.extend([a, b])
    expected = ''.join(f'{v}\n' for v in answers).encode()
    assert run_source(functions) == (0, expected)
    print('ok incremental fold and bound-dependent fallback')

    # Exhaust a small signed domain against independent scalar evaluation.
    # The second transition reads n so it may group but must never resume.
    groups = """
fn rolling(n: int) -> int {
    v: int = 99
    for k in 0..n { v = v * 65537 + k }
    return v
}
fn dynamic(n: int) -> int {
    v: int = 11
    for k in 0..n { v = v * 7 + n }
    return v
}
fn a(count: int, p: int) -> int {
    total: int = 13
    for i in 0..count { total = total + rolling(4 + i / p) }
    return total
}
fn b(count: int, p: int) -> int {
    total: int = 17
    for i in 0..count { total = total + dynamic(i / p) }
    return total
}
fn main() -> int {
    for i in 0..35 {
        for j in 0..13 {
            print(a(i-2,j+1))
            print(b(i-2,j+1))
            print(a(i-2,0-j-1))
            print(b(i-2,0-j-1))
        }
    }
    return 0
}
"""
    answers = []
    for count in range(-2, 33):
        for p in range(1, 14):
            for direction in (1, -1):
                a, b = 13, 17
                for i in range(count):
                    n = direction * (i//p)
                    v = 99
                    for k in range(4+n):
                        v = signed(v*65537+k)
                    a = signed(a+v)
                    v = 11
                    for k in range(n):
                        v = signed(v*7+n)
                    b = signed(b+v)
                answers.extend([a, b])
    expected = ''.join(f'{v}\n' for v in answers).encode()
    assert run_source(groups) == (0, expected)
    print('ok', len(answers), 'signed grouped reductions with and without prefix reuse')

    # Test both sides of the table limit. The table may never assume the
    # quotient fits, or read P[4097]. Negative and wide periods use fallback.
    module = (ROOT / 'examples/mixed/incremental.void').read_text()
    pairs = [(4095, 1), (4096, 1), (4097, 1), (8191, 2), (8193, 2),
             (37, 1 << 40), (5, -2), (0, 0), (-1, 0)]
    source = module + '\nfn main() -> int {\n'
    answers = []
    def literal(x):
        return str(x) if x >= 0 else f"0{x}"

    for n, p in pairs:
        source += f'print(sample({literal(n)},{literal(p)}))\n'
        v, step, total = 1, 0, 0
        for i in range(n):
            if p < 0:
                total += transform(2000-i//(-p))
                continue
            while step < 2000+i//p:
                v = (v*13+step) % 100003
                step += 1
            total += v+7
        answers.append(total)
    source += 'return 0\n}\n'
    assert run_source(source) == (0, ''.join(f'{v}\n' for v in answers).encode())
    print('ok table limits, wide inputs and fallback')

    # Speculation into a future trap must not abort compilation or cause
    # an exception when that iteration isn't requested at run time.
    for step in ['v / (7-k)', '(0-9223372036854775807-1) % (k-8)']:
        program = groups.split('fn dynamic')[0].replace('v * 65537 + k', step)
        program += """
fn safe(n: int, p: int) -> int {
    total: int = 0
    for i in 0..n { total = total + rolling(4 + i / p) }
    return total
}
fn main() -> int {
    print(safe(0,0))
    print(safe(1,1))
    return 0
}
"""
        value = 99
        for k in range(4):
            value = value//(7-k) if step.startswith('v') else -((1<<63) % (8-k))
        assert run_source(program) == (0, f'0\n{value}\n'.encode())
    print('ok speculative constant-evaluation traps')

    # Observe the actual emitted ELF, including discarded dirty queues.
    import hashlib
    phases = (ROOT / 'compiler/state/examples/phases.void').read_text()
    counters = []
    hits = []
    status, output = run_source(phases, counters, scatter=hits)
    assert hits == [8], hits
    assert status == 0 and hashlib.sha256(output).hexdigest() == (
        '9933ec704de4025ae95a53d9850161ce660be331908070f3eab7a36c3edf1aaf')
    assert counters == [1, 1, 0], counters
    print('ok full phased trace, active mask / promotions / demotions', counters)

    # The scalar comparison adds an identity operation that prevents
    # matching the RHS. Check the next draw as well as every final field.
    for plan in ('','plan flat','plan blocks'):
        for field,offset,trips,slots,raw in [
                ('s',0,0,128,False),('s',0,1,128,True),
                ('s',623,67,128,True),('s',1,945,64,False),
                ('s',615,316,128,False),('s',624,129,1,False),
                ('x',623,601,1,True),('x',0,7,64,False)]:
            draw = 'rand()' if raw else 'rand() % 1024'
            slot = f'rand() % {slots}'
            body = (f'let cell = {slot}\nt[cell].{field} = {draw}'
                    if offset%2 else f't[{slot}].{field} = {draw}')
            src = f"""state t(g,s,id,x)
query win = max(s) by g[1] tie id {plan}
seed 702
for k in 0..128 {{ put t[k] = (0,k,k,0) }}
for k in 0..{offset} {{ let discarded = rand() }}
for k in 7..{7+trips} {{ {body} }}
print(win(0))
print(rand())
dump t
"""
            counts = []
            slow = src.replace(body,body+' + 0')
            expected = run_source(slow)
            assert expected[0] == 0
            assert run_source(src,scatter=counts) == expected, (plan,body,trips)
            dense = trips > 0 and (field=='x' or (trips>=64 and slots>32))
            assert counts == [int(dense)], (plan,body,counts)
    # A dead slot outside the addressed prefix still selects checked mode.
    # A dead addressed slot must stop after the RHS; a later print is forbidden.
    setup = """state t(g,id,s,x)
query pick = min(s) by g[1] tie id
for k in 0..32 { put t[k] = (0,k,k,0) }
"""
    for field in ('s','x'):
        body = f'for w in 0..400 {{ t[rand() % 4].{field} = rand() % 1 }}\n'
        for hole,code in [(31,0),(0,1)]:
            counts = []
            src = setup+f'delete t[{hole}]\n'+body+'print(rand())\ndump t\n'
            result = run_source(src,scatter=counts)
            assert result[0] == code and counts == [0]
            assert result == run_source(src.replace('% 1 }','% 1 + 0 }'))
    # Writes to an outer binding, extra statements and observable reads
    # must retain their complete source-level behavior.
    for body in ['slot = rand() % 32 t[slot].s = rand()',
                 'let j = rand() % 32 t[j].s = rand() print(pick(0))',
                 't[rand() % 32].s = rand() + pick(0)',
                 't[rand() % 32].s = rand() slot = slot + 1']:
        src = setup+'let slot = 42\nfor w in 0..88 { '+body+' }\nprint(slot)\ndump t\n'
        counts = []
        assert run_source(src,scatter=counts)[0] == 0 and counts == [0], body
    print('ok batched writes, draw order, collisions, refill boundaries and checked holes')

    # The first speculative rebuild after a sparse phase must not trap
    # a later write-only phase in the tree plan.
    extra = """for burst in 0..2 {
    for w in 0..16384 { jobs[rand() % 16384].priority = rand() }
    print(front(0))
}
dump jobs"""
    changed = phases.replace('dump jobs',extra)
    after = []
    assert run_source(changed,after) == run_source(changed.replace('tie id','tie id plan flat'))
    assert after == [0,1,1], after
    print('ok bounded block retention followed by demotion on a second dense phase')

    phase_test = """state q(g,id,s)
query first = min(s) by g[1] tie id PLAN
for i in 0..1024 { put q[i] = (0,i,i) }
for a in 0..4 {
    let winner = first(0)
    q[winner].s = 9000
    print(first(0))
    let current = first(0)
    q[current].s = 9001
    for j in 0..1024 { q[j].s = 1024 - j }
    print(first(0))
    delete q[1023]
    print(first(0))
    put q[1023] = (0,1023,1023)
    each q.s += id
    print(first(0))
}
dump q
"""
    for plan, stats in [('plan flat', [0,0,0]), ('plan blocks', [1,0,0]), ('', [0,7,7])]:
        actual = []
        result = run_source(phase_test.replace('PLAN',plan),actual)
        if plan == 'plan flat':
            reference = result
        assert result[0] == 0 and result == reference
        assert actual == stats, (plan,actual)
    print('ok pinning, full rebuilds, deletion and bulk invalidation')

    # A score update may compute its RHS by repairing the same index.
    # The original destination slot must survive the nested query.
    nested = """state t(g,id,s)
query top = max(s) by g[1] tie id PLAN
for i in 0..1024 { put t[i] = (0,i,i) }
t[1023].s = 0
t[7].s = top(0) + 100
print(top(0))
t[7].s = 1
t[3].s = top(0) + top(0)
print(top(0))
each t.s += id
t[0].s = 4294967295
print(top(0))
"""
    for plan in ['','plan flat','plan blocks']:
        program = nested.replace('PLAN',plan)
        assert run_source(program) == (0,b'7\n3\n0\n')
        for index in [3,1024,4294967295]:
            bad = program + f'delete t[3]\neach t.s += id\nt[{index}].s = 0\n'
            assert run_source(bad)[0] == 1
    print('ok nested queries, max direction and missing-slot failures while dirty')

    # Force every generated candidate through timed comparisons, including
    # a nonzero affine bias, reversed ties, score extremes and a hole.
    kernel = """state rows(g,score,id)
query win = DIRECTION(score) by g[1] tie id plan blocks
for i in 0..16384 { put rows[i] = (0,INITIAL,TIE) }
each rows.score += score
print(win(0))
rows[0].score = 0
each rows.score += score
print(win(0))
delete rows[1]
each rows.score += score
print(win(0))
put rows[1] = (0,0,3)
each rows.score += score
print(win(0))
rows[1].id = 78
each rows.score += score
print(win(0))
"""
    for direction in ['min','max']:
        for tie,mode in [('i + 77',2),('16384 - i',1)]:
            source = kernel.replace('DIRECTION',direction).replace('TIE',tie).replace('INITIAL','i % 13')
            reference = run_source(source.replace('plan blocks','plan flat'), deny='map')
            stats = []
            assert run_source(source,tuning=stats) == reference and reference[0] == 0
            assert stats[5:8] == [mode,12,2 if mode == 2 else 1] and stats[9] and stats[10] >= 1 and not stats[11], stats
            # A hole misses its own block. A changed tie now switches
            # the reduction family without losing the first winner.
            assert stats[10] == 1, stats
            if mode == 2:
                assert stats[3] == 0, stats
    for why in ['map','seal']:
        stats = []
        assert run_source(source,tuning=stats,deny=why) == reference
        assert stats[5] == 0xffffffff and not stats[9]
    print('ok generated kernels, runtime guards, RW to RX and denied mapping fallback')

    # A family switch after every block must neither discard unfinished
    # samples nor use the other family's winner. 96 observations consist
    # of 63 cold blocks, 12+12 probes and 9 ordinary dispatches.
    for direction in ('min','max'):
        alternating = f"""state t(g,id,s,d)
query win = {direction}(s) by g[1] tie id plan flat
for i in 0..128 {{ put t[i] = (0,i+13,0,4294967295) }}
for k in 0..48 {{
    t[1].id = 1
    each t.s += d
    print(win(0))
    t[1].id = 14
    each t.s += d
    print(win(0))
}}
"""
        stats = []
        assert run_source(alternating,tuning=stats) == (0,b'1\n13\n'*48)
        assert stats[5:8] == [2,12,2] and stats[9:12] == [9,0,0], stats
        for why in ('map','seal'):
            assert run_source(alternating,deny=why) == (0,b'1\n13\n'*48)
    print('ok interleaved partial samples and independent shape winners')

    # All 128 lane positions, including the score sentinel edge. Force
    # a max and min in the final partial block after the search is warm.
    for direction, neutral, best in [('max',0,4294967295), ('min',4294967295,0)]:
        for plan in ['flat','blocks']:
            source = f"""state t(g,id,s,z)
query top = {direction}(s) by g[1] tie id plan {plan}
for i in 0..1027 {{ put t[i] = (0,i+11,{neutral},0) }}
for i in 0..160 {{
    t[i].s = {best}
    each t.s += z
    print(top(0))
    t[i].s = {neutral}
}}
t[1026].s = {best}
print(top(0))
each t.s += z
print(top(0))
"""
            answers = list(range(11,171)) + [1037,1037]
            stats = []
            assert run_source(source,tuning=stats) == (0,''.join(f'{v}\n' for v in answers).encode())
            assert stats[5] == 2 and stats[7] >= 2 and not stats[11], stats
    print('ok tuned flat and block scans, tails, extremes and periodic reselection')

    # Register trip counters are legal only when the source counter is
    # never observed and every helper on the path preserves the register.
    loops = """state q(g,s,id)
query hi = max(s) by g[1] tie id
put q[0] = (0,1,0)
let n = 0
for a in 9..3 { n = n + 99 }
for b in 4..4 { n = n + 77 }
for c in 4294967292..4294967295 { n = n + 1 }
print(n)
for d in 0..10 {
    d = d + 1
    n = n + d
}
print(n)
for outer in 1..4 {
    for inner in 3..6 { n = n + 2 }
}
print(n)
for k in 0..6 { q[0].s = hi(0) + k }
dump q
"""
    assert run_source(loops) == (0,b'3\n28\n46\n0\n5\n0\n')
    for case in ('e13_state_uninitialized','e14_state_uninitialized_counter'):
        source = (ROOT/'compiler/tests/e2e'/(case+'.void')).read_bytes()
        files = {'test.void':io.BytesIO(source)}
        status, log = execute(compiler, ['voidc','test.void','test.elf'], files)
        assert status != 0 and b'syntax error' in log, (case,status,log)
    assert run_source(setup + 'let a = 2\na = a + 1\nfor i in a..i+2 { print(i) }\n') == (0,b'3\n4\n')
    print('ok register counter, empty/reversed ranges, initialization scope, mutation and nested loops')

    # The initial producer can omit all but one period of key comparisons.
    # Compare ragged groups, empty groups, both directions and arbitrary
    # arithmetic with a scalar oracle that holds every row independently.
    for bound,n,period in [(1,1,1),(1,513,1),(8,5,8),(8,19,8),(64,513,64),(9,27,4)]:
        for high in (False,True):
            for scored in (False,True):
                expression = '(i * factor + 23) % 17' if scored else 'i'
                source = f"""state t(s,id,g,x,y)
query best = {'max' if high else 'min'}(s) by g[{bound}] tie id
let factor = 7
for i in 0..{n} {{ put t[i] = ({expression},i,i % {period},i + 42,0) }}
"""
                scores = [(i*7+23)%17 if scored else i for i in range(n)]
                expected = []
                def winner(g):
                    return min(((scores[i]*(-1 if high else 1),i)
                                for i in range(n) if i%period==g),
                               default=(0,4294967295))[1]
                for g in range(bound):
                    source += f'print(best({g}))\n'
                    expected.append(winner(g))
                for tick in range(min(n+3,70)):
                    g = tick % min(n,period)
                    val = 0 if high else n+tick
                    source += f't[best({g})].s = {val}\nprint(best({g}))\n'
                    scores[winner(g)] = val
                    expected.append(winner(g))
                source += 'each t.x += id\ndump t\n'
                for i in range(n):
                    expected.extend([scores[i],i,i%period,2*i+42,0])
                output = ''.join(f'{v}\n' for v in expected).encode()
                assert run_source(source) == (0,output), (bound,n,period,high,scored)
    # A non-head change, deletion, and replacement must end direct advancement.
    for change in ['t[2].s = 5000','delete t[2]','put t[2] = (0,2,5000)']:
        source = f"""state t(g,id,s)
query front = min(s) by g[1] tie id
for i in 0..1024 {{ put t[i] = (0,i,i) }}
t[0].s = 1024
{change}
t[1].s = 1025
print(front(0))
"""
        assert run_source(source) == (0,b'3\n'), change
    # All expression calls, nested loops and earlier inserts force fallback.
    prelude = 'state t(g,id,s)\nquery front = min(s) by g[1] tie id\n'
    for body,answer in [
        ('put t[9] = (0,9,0)\nfor i in 0..5 { put t[i] = (0,i,i+1) }',9),
        ('for i in 0..5 { put t[i] = (0,i,front(0)) }',1),
        ('for i in 0..5 { put t[i+1] = (0,i,i) }',0),
        ('for i in 3..3 { put t[i] = (0,i,i) }',4294967295),
        ('for j in 0..2 { for i in 0..5 { put t[i] = (0,i,j-i) } }',1),
        ('for i in 0..8 { put t[i] = (0,i,i) t[i].s = 8-i }',7),
    ]:
        assert run_source(prelude+body+'\nprint(front(0))\n') == (0,f'{answer}\n'.encode()), body
    for invalid in ['(1,i,i)','(0,4294967295,i)','(0,i,i % 0)']:
        assert run_source(prelude+f'for i in 0..3 {{ put t[i] = {invalid} }}\n')[0] == 1
    # Alternate short and wide fields across many flushes, with holes.
    values = [0,9,10,99,100,999,1000,999999,1000000,4294967295]
    source = 'state t(g,id,'+','.join('x'+str(i) for i in range(len(values)))+')\n'
    source += 'query first = min(x0) by g[1] tie id\nprint(42)\n'
    source += 'for i in 0..4097 { put t[i] = (0,i,'+','.join(map(str,values))+') }\n'
    source += 'delete t[121]\ndelete t[4000]\ndump t\n'
    stream = '42\n'+''.join(f'{v}\n' for i in range(4097) if i not in (121,4000)
                            for v in [0,i,*values])
    assert run_source(source) == (0,stream.encode())
    # Adjacent slot-derived columns can diverge. Preserve decimal width,
    # sparse rows and delayed motion, including across buffer boundaries.
    pairs = """state t(g,x,id,y)
query first = min(y) by g[1] tie id
for i in 0..10007 { put t[i] = (0,i,i,i) }
delete t[999]
t[1000].id = 17
t[1001].id = 4294967294
t[1002].y = 4294967295
print(first(0))
dump t
"""
    for program in [pairs, pairs.replace('dump t','each t.x += y\ndump t'),
                    pairs.replace('delete t[999]','t[999].x = 42')]:
        unfused = program.replace('0,i,i,i','0,i+0,i+0,i+0')
        reference = run_source(unfused)
        assert reference[0] == 0 and run_source(program) == reference
    print('ok fused initial columns, guarded heads, fallbacks and dump cursor flushes')

    # Inspect the live ELF arena before the first mutation can trigger
    # runtime order discovery. Only a verified permutation starts in mode 4.
    for bound,n,factor,mod,certified in [
            (2,16,3,16,True),(4,128,255,128,True),(8,256,4294967295,256,True),
            (64,1024,37,1024,True),(8,256,10,256,False),(8,130,5,128,False),
            (8,256,7,128,False),(4,128,11,127,False)]:
        for high in (False,True):
            term = f'{factor} * i' if high else f'i * {factor}'
            program = f"""state t(g,id,s)
query first = {'max' if high else 'min'}(s) by g[{bound}] tie id
for i in 0..{n} {{ put t[i] = (i % {bound},i,({term}) % {mod}) }}
"""
            rows = [(i*factor & 0xffffffff) % mod for i in range(n)]
            def top(g):
                return min(range(g,n,bound),key=lambda i: (-rows[i] if high else rows[i],i))
            stream = []
            for g in range(bound):
                stream.append(top(g))
                program += f'print(first({g}))\n'
            modes = []
            expected = ''.join(f'{v}\n' for v in stream).encode()
            assert run_source(program,group_mode=modes) == (0,expected)
            assert modes == [4 if certified else 0], (bound,n,factor,mod,high,modes)
            for tick in range(36):
                g = tick%bound
                val = 0 if high else n+tick
                if tick==30:
                    val = 4294967295 if high else 0
                rows[top(g)] = val
                stream.append(top(g))
                program += f't[first({g})].s = {val}\nprint(first({g}))\n'
            expected = ''.join(f'{v}\n' for v in stream).encode()
            assert run_source(program) == (0,expected), (bound,n,factor,mod,high)
    print('ok verified modular strides, min/max, non-bijective and mismatched fallbacks')

    # A stride is a membership property independent of scores. Validate
    # summaries before and after moving a slot to the wrong lane.
    for direction in ('min','max'):
        for g in (2,64):
            program = f"""state t(g,id,s)
query win = {direction}(s) by g[{g}] tie id
for i in 0..4101 {{ put t[i] = (i % {g},i,(i * i) % 8192) }}
for k in 0..140 {{
    let lane = k % {g}
    let id = win(lane)
    t[id].s = {'20000+k' if direction=='min' else '0'}
    print(win(lane))
}}
delete t[4096]
put t[131071] = ({g-1},99999,121)
t[0].id = 9001
print(win(0))
print(win({g-1}))
"""
            def check_mode(expected):
                modes = []
                ref = run_source(program.replace('tie id','tie id plan flat'))
                assert ref[0] == 0
                assert run_source(program,group_mode=modes) == ref
                assert modes == [expected], (direction,g,modes)
            check_mode(5)
            # Force materialization even if the moved row did not win.
            program += f"""t[0].g = {g-1}
put t[2] = (0,2,{'0' if direction=='min' else '4294967295'})
delete t[2]
print(win(0))
print(win({g-1}))
"""
            check_mode(2)
    print('ok implicit group stride, changed ties, holes, growth and bitmap recovery')

    # Reprioritize in two groups, then move winners, replace rows, grow to
    # the last slot, invalidate all scores, and observe an empty group.
    # The oracle always recomputes from records, without cached answers.
    for direction in ['min','max']:
        for bound in [2,64]:
            last = bound-1
            high = direction == 'max'
            initial = '8192 - i' if high else 'i'
            changed = 'tick' if high else '8192 + tick'
            program = f"""state t(g,s,id)
query pick = {direction}(s) by g[{bound}] tie id
for i in 0..4101 {{ put t[i] = ((i%2)*{last},{initial},i) }}
for tick in 0..260 {{
    let g = (tick%2)*{last}
    let winner = pick(g)
    t[winner].s = {changed}
    print(pick(g))
}}
t[260].g = {last}
t[261].g = 0
print(pick({last}))
print(pick(0))
delete t[262]
put t[131071] = ({last},4294967295,99999)
print(pick(0))
print(pick({last}))
put t[131071] = (0,0,7)
delete t[263]
print(pick({last}))
print(pick(0))
each t.s += id
print(pick(0))
print(pick({last}))
"""
            rows = {i: [(i%2)*last,8192-i if high else i,i] for i in range(4101)}
            def pick(g):
                return min(((-s if high else s,idx) for group,s,idx in rows.values()
                            if group == g), default=(0,4294967295))[1]
            answers = []
            for tick in range(260):
                g = (tick%2)*last
                rows[pick(g)][1] = tick if high else 8192+tick
                answers.append(pick(g))
            rows[260][0], rows[261][0] = last,0
            answers.extend([pick(last),pick(0)])
            del rows[262]
            rows[131071] = [last,4294967295,99999]
            answers.extend([pick(0),pick(last)])
            rows[131071] = [0,0,7]
            del rows[263]
            answers.extend([pick(last),pick(0)])
            for row in rows.values():
                row[1] = (row[1]+row[2]) & 0xffffffff
            answers.extend([pick(0),pick(last)])
            if bound == 64:
                program += 'put t[7000] = (38,12,13)\ndelete t[7000]\nprint(pick(0))\nprint(pick(38))\n'
                answers.extend([pick(0),4294967295])
            expected = ''.join(f'{v}\n' for v in answers).encode()
            stats = []
            assert run_source(program,tuning=stats) == (0,expected), (direction,bound,stats)
            if bound == 2:
                # A dense rotation needs no executable mapping. Subsequent
                # moves force bitmap creation, but only a few scans.
                assert stats[5] == 0 and not stats[7] and stats[4] < 64, stats
            else:
                assert stats[5] == 3 and stats[7] and stats[9] and not stats[11], stats
            assert run_source(program,deny='seal') == (0,expected)
            assert run_source(program.replace('tie id','tie id plan flat')) == (0,expected)
    # Independent strides, both directions. Run past one complete lane
    # to force exhaustion, and separately break the invariant via writes.
    for high in (False,True):
        for m in (1, 11, 253):
            expr = f'(i * {m}) % 512'
            score = f'1024 - ({expr})' if high else expr
            changed = '512 - k' if high else '1024 + k'
            initial = f"""state t(g,s,id)
query pick = {'max' if high else 'min'}(s) by g[8] tie id
for i in 0..512 {{ put t[i] = (i % 8,{score},i) }}
for k in 0..120 {{
    let id = pick(k % 8)
    t[id].s = {changed}
    print(pick(k % 8))
}}
"""
            stats = []
            oracle = run_source(initial.replace('tie id','tie id plan flat'))
            assert oracle[0] == 0
            assert run_source(initial,tuning=stats) == oracle
            assert not any(stats[4:12]), (m,high,stats)
            for extra in ["""
for k in 0..70 {
    let w = pick(7)
    t[w].s = 4000 + k
    print(pick(7))
}
""", """
let w = pick(7)
t[w].g = 0
delete t[400]
put t[512] = (7,1,512)
print(pick(0))
print(pick(7))
each t.s += id
print(pick(0))
print(pick(7))
""", """
each t.s += id
print(pick(2))
let w = pick(1)
delete t[w]
print(pick(1))
"""]:
                source = initial + extra
                oracle = run_source(source.replace('tie id','tie id plan flat'))
                assert oracle[0] == 0 and run_source(source) == oracle, (m,high,extra)
    print('ok dense and cyclic order, exhaustion, migration, growth and bulk reset')

    # The highest group must drop its certified suffix on a winning
    # reinsertion, even when the new slot precedes the advanced head.
    disrupt = """state q(g,s,id)
query front = min(s) by g[64] tie id
for i in 0..1024 { put q[i] = (63,i,i) }
for k in 0..150 {
    let id = front(63)
    q[id].s = k + 1024
    print(front(63))
}
q[150].s = 1
print(front(63))
q[150].s = 2000
print(front(63))
"""
    assert run_source(disrupt) == (0,''.join(f'{i}\n' for i in [*range(1,151),150,151]).encode())
    print('ok adaptive group scans, cross-group moves, lazy chunks and slot 131071')
