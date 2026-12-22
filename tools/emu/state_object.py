"""Load the relocation-free state .text and call it under the x86-64 SysV ABI."""
import struct

from unicorn import Uc, UC_ARCH_X86, UC_MODE_64, UC_HOOK_INSN, UC_HOOK_MEM_WRITE
from unicorn.x86_const import (UC_X86_INS_SYSCALL, UC_X86_REG_RAX,
    UC_X86_REG_RCX, UC_X86_REG_R8, UC_X86_REG_RBX, UC_X86_REG_RBP, UC_X86_REG_RDI, UC_X86_REG_RSI,
    UC_X86_REG_RDX, UC_X86_REG_RSP, UC_X86_REG_RIP, UC_X86_REG_R12,
    UC_X86_REG_R13, UC_X86_REG_R14, UC_X86_REG_R15)


def check_object(obj, name, expected, *, jit=False, invalid=False, virtual=(), words=None):
    assert obj[:6] == b'\x7fELF\x02\x01' and struct.unpack_from('<H',obj,16)[0]==1
    shoff = struct.unpack_from('<Q',obj,40)[0]
    def section(i):
        offset,size = struct.unpack_from('<QQ',obj,shoff+i*64+24)
        return obj[offset:offset+size]
    text = section(1)
    symbol,info,other,index,value,_ = struct.unpack_from('<IBBHQQ',section(2),24)
    assert (info,other,index)==(18,0,1) and value<len(text)
    prefix = 'void_feed_' if words is not None else 'void_run_'
    assert section(3)[symbol:].split(b'\0')[0]==(prefix+name).encode()
    def export(i,kind):
        sym,info,other,idx,offset,_ = struct.unpack_from('<IBBHQQ',section(2),24*i)
        assert (info,other,idx)==(18,0,1) and offset<len(text)
        assert section(3)[sym:].split(b'\0')[0]==('void_'+kind+'_'+name).encode()
        return offset
    work=export(2,'work')
    required=export(3,'bytes')
    assert not section(6)
    cpu = Uc(UC_ARCH_X86,UC_MODE_64)
    code, stack, arena, kernel = 0x410000,0x800000,0x12000000,0x30000000
    cpu.mem_map(code,(len(text)+4095)&~4095,5)
    cpu.mem_write(code,text)
    cpu.mem_map(stack,65536,3)
    if words:
        stream = struct.pack(f'<{len(words)}I',*words)
        size = (len(stream)+4095)&~4095
        # Permit reads only, with an unmapped page exactly at the end.
        cpu.mem_map(0x900000,size,1)
        base = 0x900000+size-len(stream)
        cpu.mem_write(base,stream)
    saved = (UC_X86_REG_RBX, UC_X86_REG_RBP, UC_X86_REG_R12,
             UC_X86_REG_R13, UC_X86_REG_R14, UC_X86_REG_R15)
    mappings = {}
    def reject_store(cpu,access,address,size,value,_):
        raise AssertionError(f'virtual column written at {address:#x}')
    for column in virtual:
        # NS_COL follows the RNG arrays and liveness bitmap. Account
        # for the ABI wrapper's 16-byte prefix before the state arena.
        begin = arena+16+576+624*8+131072+column*131072*4
        cpu.hook_add(UC_HOOK_MEM_WRITE,reject_store,None,begin,begin+131072*4-1)
    def syscall(cpu,_):
        op,a,b,c = (cpu.reg_read(r) for r in
                    (UC_X86_REG_RAX,UC_X86_REG_RDI,UC_X86_REG_RSI,UC_X86_REG_RDX))
        calls.append(op)
        if op==9:
            address = kernel if b==4096 else arena
            assert a==0 and c==3 and address not in mappings and b%4096==0
            if mode=='oom' or (mode=='nojit' and address==kernel):
                result = -12
            else:
                mappings[address] = b
                cpu.mem_map(address,b,3)
                result = address
        elif op==10:
            assert a==kernel and mappings[a]==b==4096 and c==5
            if mode=='seal':
                result = -13
            else:
                cpu.mem_protect(a,b,c)
                result = 0
        elif op==11:
            assert mappings.pop(a)==b
            cpu.mem_unmap(a,b)
            result = 0
        elif op==1:
            assert a==77 and c>0
            result = -9 if mode=='write' else min(97,c)
            if result>0:
                output.extend(cpu.mem_read(b,result))
        else:
            raise AssertionError(f'unexpected system call {op}')
        cpu.reg_write(UC_X86_REG_RAX,result&((1<<64)-1))

    cpu.hook_add(UC_HOOK_INSN,syscall,None,1,0,UC_X86_INS_SYSCALL)
    sp=stack+65536-8
    cpu.mem_write(sp,struct.pack('<Q',code-1))
    cpu.reg_write(UC_X86_REG_RSP,sp)
    cpu.emu_start(code+required,code-1,count=8)
    need=cpu.reg_read(UC_X86_REG_RAX)
    assert 0<need<=16*1024*1024 and need%4096==0
    scratch=0x21000000
    cpu.mem_map(scratch,need,3)
    cpu.mem_write(scratch,b'\xa5'*need)
    for mode in ['oom','write','ok']+(['nojit','seal'] if jit else [])+['ok','small','borrow','borrow']:
        output,calls = bytearray(),[]
        sp = stack+65536-8
        cpu.mem_write(sp,struct.pack('<Q',code-1))
        cpu.reg_write(UC_X86_REG_RSP,sp)
        cpu.reg_write(UC_X86_REG_RDI,77)
        if words is not None:
            cpu.reg_write(UC_X86_REG_RSI,base if words else 0)
            cpu.reg_write(UC_X86_REG_RDX,len(words))
        for i,r in enumerate(saved):
            cpu.reg_write(r,0x123456789100+i)
        borrowed=mode in ('small','borrow')
        cpu.reg_write(UC_X86_REG_RCX,scratch)
        cpu.reg_write(UC_X86_REG_R8,need-int(mode=='small'))
        cpu.emu_start(code+(work if borrowed else value),code-1,count=30000000)
        assert cpu.reg_read(UC_X86_REG_RIP)==code-1
        assert cpu.reg_read(UC_X86_REG_RSP)==sp+8 and not mappings
        assert all(cpu.reg_read(r)==0x123456789100+i for i,r in enumerate(saved))
        failed = invalid or mode in ('oom','write','small')
        assert cpu.reg_read(UC_X86_REG_RAX)==int(failed), (mode,calls)
        assert output==(b'' if failed else expected),mode
        if jit and mode not in ('oom','small'):
            assert calls.count(9)==2-int(borrowed) and calls.count(10)==int(mode!='nojit'),calls
