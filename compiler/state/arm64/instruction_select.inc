%ifndef VOID_A64_SELECT_INC
%define VOID_A64_SELECT_INC
; Compile a single straight-line IR block into an AAPCS64 leaf function.
; rdi=IR context, rsi=empty emitter context, rdx=caller-owned byte scratch
; rcx=scratch capacity. Scratch tracks defined virtual registers.
; All virtual registers have stack homes; x9/x10/x11 are scratch registers.
; Returns 0 or -1. On failure logical output length is reset to zero.
; Requires builder.inc, emitter.inc and operands.inc.
%macro SELECT_CHECK 0
    test eax,eax
    jnz .fail
%endmacro
%macro SELECT_WORD 1
    mov rdi,r13
    mov esi,%1
    call a64_emit_word
    SELECT_CHECK
%endmacro
%macro SELECT_LOAD 2
    mov rcx,[r15+%2]
    cmp rcx,[r12+SI_REGS]
    jae .fail
    cmp byte [r14+rcx],1
    jne .fail
    shl rcx,3
    mov rdi,r13
    mov esi,%1
    mov edx,31
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
%endmacro
si_compile_leaf:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp,8
    mov r12,rdi
    mov r13,rsi
    mov r14,rdx
    cmp qword [r13+AE_LEN],0
    jne .reject
    cmp qword [r13+AE_LCOUNT],0
    jne .reject
    cmp qword [r13+AE_FCOUNT],0
    jne .reject
    mov rax,[r12+SI_REGS]
    cmp rax,510
    ja .fail
    cmp rax,rcx
    ja .fail
    mov rcx,rax
    mov rdi,r14
    xor eax,eax
    cld
    rep stosb
    mov rax,[r12+SI_COUNT]
    cmp rax,[r12+SI_CAP]
    ja .fail
    cmp rax,2
    jb .fail
    cmp qword [r12+SI_BLOCKS],1
    jne .fail
    mov r15,[r12+SI_BUF]
    cmp dword [r15],SI_BLOCK
    jne .fail
    cmp qword [r15+8],0
    jne .fail
    mov rbp,[r12+SI_REGS]
    lea rbp,[rbp*8+15]
    and rbp,-16
    mov rdi,r13
    mov esi,31
    mov edx,31
    mov ecx,ebp
    mov r8d,0xd1000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov ebx,1
.next:
    add r15,SI_RECORD
    cmp rbx,[r12+SI_COUNT]
    jae .fail
    mov eax,[r15]
    cmp eax,SI_RETURN
    je .return
    cmp eax,SI_CONST
    je .constant
    cmp eax,SI_ADD
    je .binary
    cmp eax,SI_SUB
    jne .fail
.binary:
    SELECT_LOAD 9,8
    SELECT_LOAD 10,16
    mov rdi,r13
    mov esi,11
    mov edx,9
    mov ecx,10
    mov r8d,0x8b000000
    cmp dword [r15],SI_ADD
    je .alu
    mov r8d,0xcb000000
.alu:
    call a64_emit_rrr
    SELECT_CHECK
    jmp .store
.constant:
    mov rdi,r13
    mov esi,11
    mov rdx,[r15+8]
    call a64_emit_imm64
    SELECT_CHECK
.store:
    mov ecx,[r15+4]
    cmp rcx,[r12+SI_REGS]
    jae .fail
    mov byte [r14+rcx],1
    shl rcx,3
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    inc rbx
    jmp .next
.return:
    inc rbx
    cmp rbx,[r12+SI_COUNT]
    jne .fail
    SELECT_LOAD 0,8
    mov rdi,r13
    mov esi,31
    mov edx,31
    mov ecx,ebp
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    SELECT_WORD 0xd65f03c0
    xor eax,eax
    jmp .exit
.fail:
    mov qword [r13+AE_LEN],0
.reject:
    mov eax,-1
.exit:
    add rsp,8
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
%unmacro SELECT_CHECK 0
%unmacro SELECT_WORD 1
%unmacro SELECT_LOAD 2
%endif
