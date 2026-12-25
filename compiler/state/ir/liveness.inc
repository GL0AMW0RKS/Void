%ifndef VOID_SI_LIVENESS_INC
%define VOID_SI_LIVENESS_INC
; SysV host ABI: rdi=IR context, rsi=workspace, rdx=workspace bytes.
; Up to 64 virtual registers and SI_MAX_BLOCKS blocks. 48 bytes per block:
; use, def, live-in, live-out, successors, seen/terminated flags.
; SL_SUCC retains its u64 bitmask when block count <=64. For larger CFGs
; two u32 successor IDs+1 (zero = no edge) encode the at-most-two edges.
; Returns 0 or -1. Workspace is invalid on failure.
%define SL_STRIDE 48
%define SL_USE 0
%define SL_DEF 8
%define SL_IN 16
%define SL_OUT 24
%define SL_SUCC 32
%define SL_FLAGS 40
%macro SL_READ 1
    mov rcx,[r8+%1]
    cmp rcx,[r12+SI_REGS]
    jae .bad
    mov rax,1
    shl rax,cl
    mov rdx,[r9+SL_DEF]
    not rdx
    and rax,rdx
    or [r9+SL_USE],rax
%endmacro
si_liveness:
    push r12
    push r13
    push r14
    push r15
    push rbx
    mov r12,rdi
    mov r13,rsi
    mov r14,[r12+SI_BLOCKS]
    test r14,r14
    jz .bad
    cmp r14,SI_MAX_BLOCKS
    ja .bad
    cmp qword [r12+SI_REGS],64
    ja .bad
    imul rcx,r14,SL_STRIDE
    cmp rdx,rcx
    jb .bad
    mov rdi,r13
    xor eax,eax
    cld
    rep stosb
    mov r15,[r12+SI_COUNT]
    cmp r15,[r12+SI_CAP]
    ja .bad
    test r15,r15
    jz .bad
    mov r8,[r12+SI_BUF]
    cmp dword [r8],SI_BLOCK
    jne .bad
    cmp qword [r8+8],0
    jne .bad
    xor r9d,r9d
.scan:
    mov eax,[r8]
    cmp eax,SI_BLOCK
    je .block
    test r9,r9
    jz .bad
    cmp qword [r9+SL_FLAGS],1
    jne .bad
    cmp eax,SI_CONST
    je .define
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
    je .return_hva_memory
    cmp eax,SI_RESULT_HVA_MEMORY
    je .result_hva_memory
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
    cmp eax,SI_ADD
    je .binary
    cmp eax,SI_SUB
    je .binary
    cmp eax,SI_U32
    je .scalar_unary
    cmp eax,SI_MUL
    jb .term_dispatch
    cmp eax,SI_ULT
    jbe .scalar_binary
.term_dispatch:
    cmp eax,SI_RETURN
    je .return
    cmp eax,SI_RETURN_F64
    je .return
    cmp eax,SI_RETURN_F32
    je .return
    cmp eax,SI_JUMP
    je .jump
    cmp eax,SI_BRANCH
    jne .bad
    SL_READ 8
    mov rcx,[r8+24]
    cmp rcx,r14
    jae .bad
    cmp r14,64
    ja .branch_high_pair
    bts qword [r9+SL_SUCC],rcx
    jmp .branch_first
.branch_high_pair:
    lea eax,[ecx+1]
    mov [r9+SL_SUCC+4],eax
.branch_first:
    mov rcx,[r8+16]
    jmp .target
.jump:
    mov rcx,[r8+8]
.target:
    cmp rcx,r14
    jae .bad
    cmp r14,64
    ja .target_pair
    bts qword [r9+SL_SUCC],rcx
    jmp .term
.target_pair:
    lea eax,[ecx+1]
    mov [r9+SL_SUCC],eax
    jmp .term
.return:
    SL_READ 8
.term:
    mov qword [r9+SL_FLAGS],3
    jmp .next
.param:
    cmp qword [r8+8],64
    jae .bad
    jmp .define
.param_var:
    cmp qword [r8+8],1
    ja .bad
    jmp .param_reserved
.param_auto:
    cmp qword [r8+8],2
    ja .bad
    jmp .param_reserved
.param_memory:
    cmp qword [r8+8],0
    jne .bad
    cmp dword [r8+16],0
    je .bad
    cmp dword [r8+16],2048
    ja .bad
    cmp dword [r8+20],16
    ja .bad
    cmp dword [r8+20],0
    je .bad
    cmp dword [r8+24],4
    jb .bad
    cmp dword [r8+24],7
    ja .bad
    cmp dword [r8+28],4
    ja .bad
    jmp .define
.param_sret:
    cmp qword [r8+8],0
    jne .bad
    jmp .param_reserved
.param_fp:
    cmp qword [r8+8],8
    jae .bad
    jmp .param_reserved
.param_stack:
    cmp qword [r8+8],56
    jae .bad
    jmp .param_reserved
.param_stack32:
    cmp qword [r8+8],448
    jae .bad
    test byte [r8+8],3
    jnz .bad
.param_reserved:
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .define
.arg_var:
    cmp qword [r8+16],1
    ja .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .arg
.memory_arg:
    cmp dword [r8+16],0
    je .bad
    cmp dword [r8+16],2048
    ja .bad
    cmp dword [r8+20],16
    ja .bad
    cmp dword [r8+20],0
    je .bad
    cmp dword [r8+24],4
    jb .bad
    cmp dword [r8+24],7
    ja .bad
    cmp dword [r8+28],4
    ja .bad
    jmp .arg
.lane_arg:
    cmp qword [r8+16],2
    ja .bad
    cmp qword [r8+24],7
    ja .bad
    jmp .arg
.arg_sret:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    SL_READ 8
    jmp .next
.result_lane:
    cmp qword [r8+8],1
    jb .bad
    cmp qword [r8+8],3
    ja .bad
    cmp qword [r8+16],3
    ja .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .define
.return_hva_memory:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+16],1
    jb .bad
    cmp qword [r8+16],4
    ja .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .return
.result_hva_memory:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+16],1
    jb .bad
    cmp qword [r8+16],4
    ja .bad
    cmp qword [r8+24],0
    jne .bad
    SL_READ 8
    jmp .next
.return_vector:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .return
.return_vector_reg:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    SL_READ 16
    jmp .return
.return_lane:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+16],1
    jb .bad
    cmp qword [r8+16],2
    ja .bad
    cmp qword [r8+24],3
    ja .bad
    SL_READ 8
    jmp .next
.return_hfa:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+8],3
    jb .bad
    cmp qword [r8+8],4
    ja .bad
    cmp qword [r8+16],1
    jb .bad
    cmp qword [r8+16],2
    ja .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .term
.return_pair:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+24],2
    ja .bad
    SL_READ 16
    jmp .return
.return_void:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+8],0
    jne .bad
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .term
.va_start:
    cmp qword [r8+8],0
    jne .bad
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    jmp .define
.va_arg:
    cmp qword [r8+16],1
    ja .bad
    cmp qword [r8+24],0
    jne .bad
    SL_READ 8
    jmp .define
.va_end:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    SL_READ 8
    jmp .next
.load64:
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],32760
    ja .bad
    test byte [r8+24],7
    jnz .bad
    SL_READ 8
    jmp .define
.store64:
    cmp dword [r8+4],0
    jne .bad
    cmp qword [r8+24],32760
    ja .bad
    test byte [r8+24],7
    jnz .bad
    SL_READ 8
    SL_READ 16
    jmp .next
.typed_arg:
    cmp qword [r8+16],2
    ja .bad
    cmp qword [r8+24],0
    jne .bad
.arg:
    cmp dword [r8+4],64
    jae .bad
    SL_READ 8
    jmp .next
.call:
    cmp qword [r8+16],64
    ja .bad
    SL_READ 8
    jmp .define
.typed_call:
    cmp qword [r8+24],14
    ja .bad
    jmp .call
.typed_external:
    cmp qword [r8+24],14
    ja .bad
    jmp .external_fields
.external:
    cmp qword [r8+24],0
    jne .bad
.external_fields:
    cmp qword [r8+16],64
    ja .bad
    mov eax,[r8+8]
    cmp rax,[r8+8]
    jne .bad
    jmp .define
.scalar_unary:
    cmp qword [r8+16],0
    jne .bad
    cmp qword [r8+24],0
    jne .bad
    SL_READ 8
    jmp .define
.scalar_binary:
    cmp qword [r8+24],0
    jne .bad
.binary:
    SL_READ 8
    SL_READ 16
.define:
    mov ecx,[r8+4]
    cmp rcx,[r12+SI_REGS]
    jae .bad
    bts qword [r9+SL_DEF],rcx
    jmp .next
.block:
    test r9,r9
    jz .first
    cmp qword [r9+SL_FLAGS],3
    jne .bad
.first:
    mov rax,[r8+8]
    cmp rax,r14
    jae .bad
    imul rax,SL_STRIDE
    lea r9,[r13+rax]
    cmp qword [r9+SL_FLAGS],0
    jne .bad
    mov qword [r9+SL_FLAGS],1
.next:
    add r8,SI_RECORD
    dec r15
    jnz .scan
    xor ebx,ebx
.check:
    imul rax,rbx,SL_STRIDE
    cmp qword [r13+rax+SL_FLAGS],3
    jne .bad
    inc rbx
    cmp rbx,r14
    jb .check
; Monotone fixed point, starting from empty sets.
.iterate:
    xor r15d,r15d
    xor ebx,ebx
.flow:
    imul rax,rbx,SL_STRIDE
    lea r9,[r13+rax]
    mov rdx,[r9+SL_SUCC]
    xor r10d,r10d
    cmp r14,64
    ja .edge_pair
.edges:
    test rdx,rdx
    jz .merge
    bsf rcx,rdx
    btr rdx,rcx
    imul rcx,SL_STRIDE
    or r10,[r13+rcx+SL_IN]
    jmp .edges
.edge_pair:
    mov ecx,edx
    test ecx,ecx
    jz .second_edge
    dec ecx
    imul rcx,SL_STRIDE
    or r10,[r13+rcx+SL_IN]
.second_edge:
    shr rdx,32
    test edx,edx
    jz .merge
    dec edx
    imul rdx,SL_STRIDE
    or r10,[r13+rdx+SL_IN]
.merge:
    mov [r9+SL_OUT],r10
    mov rax,[r9+SL_DEF]
    not rax
    and rax,r10
    or rax,[r9+SL_USE]
    cmp rax,[r9+SL_IN]
    je .unchanged
    mov [r9+SL_IN],rax
    mov r15d,1
.unchanged:
    inc rbx
    cmp rbx,r14
    jb .flow
    test r15d,r15d
    jnz .iterate
    xor eax,eax
    jmp .exit
.bad:
    mov eax,-1
.exit:
    pop rbx
    pop r15
    pop r14
    pop r13
    pop r12
    ret
%unmacro SL_READ 1
%endif
