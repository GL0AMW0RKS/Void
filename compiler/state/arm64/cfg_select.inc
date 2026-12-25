%ifndef VOID_A64_CFG_SELECT_INC
%define VOID_A64_CFG_SELECT_INC
; Conservative definite assignment: entry definitions dominate all blocks;
; other definitions are local to their block. No entry backedges.
; Scratch requires 2 * SI_REGS bytes. Stack-home allocation.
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
si_compile_cfg:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp,24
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
    lea rdx,[rax*2]
    cmp rdx,rcx
    ja .fail
    mov rcx,rdx
    mov rdi,r14
    xor eax,eax
    cld
    rep stosb
    mov rax,[r12+SI_COUNT]
    cmp rax,[r12+SI_CAP]
    ja .fail
    cmp rax,2
    jb .fail
    cmp qword [r12+SI_BLOCKS],0
    je .fail
    xor ebx,ebx
.alloc:
    cmp rbx,[r12+SI_BLOCKS]
    jae .allocated
    mov rdi,r13
    call a64_new_label
    test rax,rax
    js .fail
    inc rbx
    jmp .alloc
.allocated:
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
    mov qword [rsp],0 ; entry block flag
    mov qword [rsp+8],0 ; terminated flag
    mov rdi,r13
    xor esi,esi
    call a64_bind_label
    SELECT_CHECK
    mov ebx,1
.next:
    add r15,SI_RECORD
    cmp rbx,[r12+SI_COUNT]
    jae .finish
    mov eax,[r15]
    cmp eax,SI_BLOCK
    je .block
    cmp qword [rsp+8],0
    jne .fail
    cmp eax,SI_JUMP
    je .jump
    cmp eax,SI_BRANCH
    je .branch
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
    cmp qword [rsp],0
    jne .store_slot
    mov rax,[r12+SI_REGS]
    add rax,rcx
    mov byte [r14+rax],1
.store_slot:
    shl rcx,3
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    inc rbx
    jmp .next
.block:
    cmp qword [rsp+8],1
    jne .fail
    mov rsi,[r15+8]
    test rsi,rsi
    jz .fail ; entry cannot be re-entered
    mov rdi,r13
    call a64_bind_label
    SELECT_CHECK
    mov qword [rsp],1
    mov qword [rsp+8],0
    mov rcx,[r12+SI_REGS]
    lea rsi,[r14+rcx]
    mov rdi,r14
    rep movsb
    inc rbx
    jmp .next
.jump:
    mov rsi,[r15+8]
    test rsi,rsi
    jz .fail
    mov rdi,r13
    xor edx,edx
    xor ecx,ecx
    call a64_emit_branch
    SELECT_CHECK
    jmp .terminate
.branch:
    SELECT_LOAD 9,8
    SELECT_WORD 0xf100013f ; cmp x9,#0
    mov rsi,[r15+16]
    test rsi,rsi
    jz .fail
    mov rdi,r13
    mov edx,AE_COND
    mov ecx,1 ; NE
    call a64_emit_branch
    SELECT_CHECK
    mov rsi,[r15+24]
    test rsi,rsi
    jz .fail
    mov rdi,r13
    xor edx,edx
    xor ecx,ecx
    call a64_emit_branch
    SELECT_CHECK
    jmp .terminate
.return:
    SELECT_LOAD 0,8
    mov rdi,r13
    mov esi,31
    mov edx,31
    mov ecx,ebp
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    SELECT_WORD 0xd65f03c0
.terminate:
    mov qword [rsp+8],1
    inc rbx
    jmp .next
.finish:
    cmp qword [rsp+8],1
    jne .fail
    mov rcx,[r13+AE_LCOUNT]
    mov rdx,[r13+AE_LABELS]
.check_labels:
    test rcx,rcx
    jz .resolve
    dec rcx
    cmp qword [rdx+rcx*8],-1
    je .fail
    jmp .check_labels
.resolve:
    mov rdi,r13
    call a64_resolve_branches
    SELECT_CHECK
    xor eax,eax
    jmp .exit
.fail:
    mov qword [r13+AE_LEN],0
    mov qword [r13+AE_LCOUNT],0
    mov qword [r13+AE_FCOUNT],0
.reject:
    mov eax,-1
.exit:
    add rsp,24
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
