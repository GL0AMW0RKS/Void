%ifndef VOID_STATE_IR_BUILDER_INC
%define VOID_STATE_IR_BUILDER_INC
; Architecture-neutral fixed-size records; x86-64 SysV compiler host.
; Context: record pointer, capacity, count, virtual register count, block count.
%define SI_BUF 0
%define SI_CAP 8
%define SI_COUNT 16
%define SI_REGS 24
%define SI_BLOCKS 32
%define SI_RECORD 32
; Current native CFG capacity; register bitmaps remain 64 bits.
%define SI_MAX_BLOCKS 256
; Record: opcode:u32, dst:u32, a:u64, b:u64, c:u64.
%define SI_BLOCK 1
%define SI_CONST 2
%define SI_ADD 3
%define SI_SUB 4
%define SI_JUMP 5
%define SI_BRANCH 6
%define SI_RETURN 7
; Integer/pointer AAPCS64 extension. PARAM dst,index; ARG index,value;
; CALL dst,target,argc (indirect). ARG sequence must precede CALL.
%define SI_PARAM 8
%define SI_ARG 9
%define SI_CALL 10
; CALL_EXTERNAL dst,symbol_id,argc (symbol ID unsigned 32-bit, c reserved zero).
%define SI_CALL_EXTERNAL 11
; Fixed scalar ABI extensions. Virtual registers carry F64 bit patterns.
; PARAM_F64 dst,index (D0-D7); PARAM_STACK dst,overflow_slot.
; ARG_TYPED ordinal,value,bank(0=GP,1=F64,2=F32),reserved=0.
; CALL[_EXTERNAL]_TYPED dst,target/ID,argc,return_bank.
; RETURN_F64 uses a virtual register containing the F64 bit pattern.
%define SI_PARAM_F64 12
%define SI_PARAM_STACK 13
%define SI_ARG_TYPED 14
%define SI_CALL_TYPED 15
%define SI_CALL_EXTERNAL_TYPED 16
%define SI_RETURN_F64 17
; Pure scalar operations: dst,a,b with c reserved zero; U32 dst,a
; with b,c reserved zero. Integer results wrap modulo 2^64; U32
; zero-extends low 32 bits; comparisons yield exactly zero or one.
%define SI_MUL 18
%define SI_AND 19
%define SI_OR 20
%define SI_XOR 21
%define SI_EQ 22
%define SI_ULT 23
%define SI_U32 24
; F32 bit patterns use low 32 bits. PARAM_STACK32 a=byte offset.
%define SI_PARAM_F32 25
%define SI_PARAM_STACK32 26
%define SI_RETURN_F32 27
; Explicit lane ABI for fixed register-passed pair/HFA2 and caller-managed sret.
%define SI_ARG_LANE 28
%define SI_RESULT_LANE 29
%define SI_RETURN_PAIR 30
%define SI_PARAM_SRET 31
%define SI_ARG_SRET 32
%define SI_RETURN_VOID 33
%define SI_STORE64 34
%define SI_LOAD64 35
%define SI_RETURN_LANE 36
%define SI_RETURN_HFA 37
; Memory aggregate descriptor: b=size|alignment<<32, c=kind|members<<32.
%define SI_ARG_MEMORY 38
%define SI_PARAM_MEMORY 39
%define SI_PARAM_AUTO 40
%define SI_RETURN_VECTOR 41
%define SI_RETURN_VECTOR_REG 42
%define SI_ARG_VAR 43
%define SI_PARAM_VAR 44
%define SI_VA_START 45
%define SI_VA_ARG 46
%define SI_VA_END 47
%define SI_RETURN_HVA_MEMORY 48
%define SI_RESULT_HVA_MEMORY 49
; rdi=context; returns ID or -1. IDs are zero based.
si_new_reg:
    mov rax,[rdi+SI_REGS]
    mov ecx,0xfffffffe
    cmp rax,rcx
    jae si_bad
    inc qword [rdi+SI_REGS]
    ret
si_new_block:
    mov rax,[rdi+SI_BLOCKS]
    mov ecx,0xfffffffe
    cmp rax,rcx
    jae si_bad
    inc qword [rdi+SI_BLOCKS]
    ret
; rdi=context, rsi=record pointer. Validate operand domains before append.
si_append:
    mov eax,[rsi]
    cmp eax,SI_BLOCK
    je .block
    cmp eax,SI_CONST
    je .dst
    cmp eax,SI_ADD
    je .binary
    cmp eax,SI_SUB
    je .binary
    cmp eax,SI_U32
    je .scalar_unary
    cmp eax,SI_MUL
    jb .old_dispatch
    cmp eax,SI_ULT
    jbe .scalar_binary
.old_dispatch:
    cmp eax,SI_JUMP
    je .jump
    cmp eax,SI_BRANCH
    je .branch
    cmp eax,SI_PARAM
    je .param
    cmp eax,SI_PARAM_F64
    je .param_fp
    cmp eax,SI_PARAM_F32
    je .param_fp
    cmp eax,SI_PARAM_STACK32
    je .param_stack32
    cmp eax,SI_PARAM_SRET
    je .param_sret
    cmp eax,SI_PARAM_MEMORY
    je .param_memory
    cmp eax,SI_PARAM_AUTO
    je .param_auto
    cmp eax,SI_PARAM_VAR
    je .param_var
    cmp eax,SI_PARAM_STACK
    je .param_stack
    cmp eax,SI_ARG
    je .arg
    cmp eax,SI_ARG_TYPED
    je .typed_arg
    cmp eax,SI_ARG_LANE
    je .lane_arg
    cmp eax,SI_ARG_MEMORY
    je .memory_arg
    cmp eax,SI_ARG_VAR
    je .arg_var
    cmp eax,SI_ARG_SRET
    je .arg_sret
    cmp eax,SI_RESULT_LANE
    je .result_lane
    cmp eax,SI_RETURN_PAIR
    je .return_pair
    cmp eax,SI_RETURN_LANE
    je .return_lane
    cmp eax,SI_RETURN_HFA
    je .return_hfa
    cmp eax,SI_RETURN_VECTOR
    je .return_vector
    cmp eax,SI_RETURN_VECTOR_REG
    je .return_vector_reg
    cmp eax,SI_RETURN_HVA_MEMORY
    je .hva_memory
    cmp eax,SI_RESULT_HVA_MEMORY
    je .hva_memory
    cmp eax,SI_RETURN_VOID
    je .return_void
    cmp eax,SI_STORE64
    je .store64
    cmp eax,SI_LOAD64
    je .load64
    cmp eax,SI_VA_START
    je .va_start
    cmp eax,SI_VA_ARG
    je .va_arg
    cmp eax,SI_VA_END
    je .va_end
    cmp eax,SI_CALL
    je .call
    cmp eax,SI_CALL_EXTERNAL
    je .external
    cmp eax,SI_CALL_TYPED
    je .typed_call
    cmp eax,SI_CALL_EXTERNAL_TYPED
    je .typed_external
    cmp eax,SI_RETURN
    je .return
    cmp eax,SI_RETURN_F64
    je .return
    cmp eax,SI_RETURN_F32
    jne si_bad
.return:
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    jmp .append
.param:
    cmp qword [rsi+8],64
    jae si_bad
    jmp .dst
.param_var:
    cmp qword [rsi+8],1
    ja si_bad
    jmp .param_reserved
.param_auto:
    cmp qword [rsi+8],2
    ja si_bad
    jmp .param_reserved
.param_memory:
    cmp qword [rsi+8],0
    jne si_bad
    cmp dword [rsi+16],0
    je si_bad
    cmp dword [rsi+16],2048
    ja si_bad
    cmp dword [rsi+20],16
    ja si_bad
    cmp dword [rsi+20],0
    je si_bad
    cmp dword [rsi+24],4
    jb si_bad
    cmp dword [rsi+24],7
    ja si_bad
    cmp dword [rsi+28],4
    ja si_bad
    jmp .dst
.param_sret:
    cmp qword [rsi+8],0
    jne si_bad
    jmp .param_reserved
.param_fp:
    cmp qword [rsi+8],8
    jae si_bad
    jmp .param_reserved
.param_stack:
    cmp qword [rsi+8],56
    jae si_bad
    jmp .param_reserved
.param_stack32:
    cmp qword [rsi+8],448
    jae si_bad
    test byte [rsi+8],3
    jnz si_bad
.param_reserved:
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .dst
.arg_var:
    cmp qword [rsi+16],1
    ja si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .arg
.memory_arg:
    cmp dword [rsi+16],0
    je si_bad
    cmp dword [rsi+16],2048
    ja si_bad
    cmp dword [rsi+20],16
    ja si_bad
    cmp dword [rsi+20],0
    je si_bad
    cmp dword [rsi+24],4
    jb si_bad
    cmp dword [rsi+24],7
    ja si_bad
    cmp dword [rsi+28],4
    ja si_bad
    jmp .arg
.lane_arg:
    cmp qword [rsi+16],2
    ja si_bad
    cmp qword [rsi+24],7
    ja si_bad
    jmp .arg
.arg_sret:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .return
.result_lane:
    cmp qword [rsi+8],1
    jb si_bad
    cmp qword [rsi+8],3
    ja si_bad
    cmp qword [rsi+16],3
    ja si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .dst
.hva_memory:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+16],1
    jb si_bad
    cmp qword [rsi+16],4
    ja si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .return
.return_vector:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .return
.return_vector_reg:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .read_two
.return_lane:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+16],1
    jb si_bad
    cmp qword [rsi+16],2
    ja si_bad
    cmp qword [rsi+24],3
    ja si_bad
    jmp .return
.return_hfa:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+8],3
    jb si_bad
    cmp qword [rsi+8],4
    ja si_bad
    cmp qword [rsi+16],1
    jb si_bad
    cmp qword [rsi+16],2
    ja si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .append
.return_pair:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+24],2
    ja si_bad
    jmp .read_two
.return_void:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+8],0
    jne si_bad
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .append
.va_start:
    cmp qword [rsi+8],0
    jne si_bad
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .dst
.va_arg:
    cmp qword [rsi+16],1
    ja si_bad
    cmp qword [rsi+24],0
    jne si_bad
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    jmp .dst
.va_end:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    jmp .return
.load64:
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],32760
    ja si_bad
    test byte [rsi+24],7
    jnz si_bad
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    jmp .dst
.store64:
    cmp dword [rsi+4],0
    jne si_bad
    cmp qword [rsi+24],32760
    ja si_bad
    test byte [rsi+24],7
    jnz si_bad
.read_two:
    mov rax,[rsi+16]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    jmp .return
.typed_arg:
    cmp qword [rsi+16],2
    ja si_bad
    cmp qword [rsi+24],0
    jne si_bad
.arg:
    cmp dword [rsi+4],64
    jae si_bad
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    jmp .append
.call:
    cmp qword [rsi+16],64
    ja si_bad
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    jmp .dst
.typed_call:
    cmp qword [rsi+24],14
    ja si_bad
    jmp .call
.typed_external:
    cmp qword [rsi+24],14
    ja si_bad
    jmp .external_fields
.external:
    cmp qword [rsi+24],0
    jne si_bad
.external_fields:
    cmp qword [rsi+16],64
    ja si_bad
    mov eax,[rsi+8]
    cmp rax,[rsi+8]
    jne si_bad
    jmp .dst
.block:
.jump:
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_BLOCKS]
    jae si_bad
    jmp .append
.branch:
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    mov rax,[rsi+16]
    cmp rax,[rdi+SI_BLOCKS]
    jae si_bad
    mov rax,[rsi+24]
    cmp rax,[rdi+SI_BLOCKS]
    jae si_bad
    jmp .append
.scalar_unary:
    cmp qword [rsi+16],0
    jne si_bad
    cmp qword [rsi+24],0
    jne si_bad
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    jmp .dst
.scalar_binary:
    cmp qword [rsi+24],0
    jne si_bad
.binary:
    mov rax,[rsi+8]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
    mov rax,[rsi+16]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
.dst:
    mov eax,[rsi+4]
    cmp rax,[rdi+SI_REGS]
    jae si_bad
.append:
    mov rax,[rdi+SI_COUNT]
    cmp rax,[rdi+SI_CAP]
    jae si_bad
    mov rcx,rax
    shl rcx,5
    add rcx,[rdi+SI_BUF]
    mov rdx,[rsi]
    mov [rcx],rdx
    mov rdx,[rsi+8]
    mov [rcx+8],rdx
    mov rdx,[rsi+16]
    mov [rcx+16],rdx
    mov rdx,[rsi+24]
    mov [rcx+24],rdx
    inc qword [rdi+SI_COUNT]
    xor eax,eax
    ret
si_bad:
    mov rax,-1
    ret
%endif
