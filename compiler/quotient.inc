; Recognize a local integer reduction acc = acc + i/d + i%e + ...
; on [constant >= 0, invariant integer). No calls, writes or hidden reads.
; Use the same prefix kernels at compilation (lower bound) and execution.
section .bss
alignb 8
qr_start resq 1
qr_end_expr resq 1
qr_acc resq 1
qr_terms resq 8
qr_ops resq 8
qr_count resq 1
section .text
try_quotient_sum:
    mov rdi,[r12+16]
    cmp rdi,-1
    je .no
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_ASSIGN
    jne .no
    cmp qword [rax+32],-1
    jne .no
    mov r8,[r12+8]
    mov r9,[rax+8]
    cmp r8,r9
    je .no
    mov [qr_acc],r9
    mov rdi,[rax+16]
    mov rdx,r8
    call .integer_local
    jc .no
    mov rdx,r9
    call .integer_local
    jc .no
    xor ecx,ecx
.term:
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    je .base
    cmp ecx,8
    je .no
    cmp qword [rax],EXPR_BINARY
    jne .no
    cmp qword [rax+8],OP_ADD
    jne .no
    mov r10,[rax+16]
    mov rdi,[rax+24]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_BINARY
    jne .no
    mov rdx,[rax+8]
    cmp rdx,OP_MOD
    je .op
    cmp rdx,OP_DIV
    jne .no
.op:
    mov [qr_ops+rcx*8],rdx
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    cmp [rax+8],r8
    jne .no
    mov rdi,rdx
    mov rax,[current_expr_type_ptr]
    cmp qword [rax+rdi*8],4
    je .no
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    mov rdx,[rax+8]
    test rdx,rdx
    jle .no
    mov [qr_terms+rcx*8],rdx
    inc ecx
    mov rdi,r10
    jmp .term
.base:
    test ecx,ecx
    jz .no
    cmp [rax+8],r9
    jne .no
    mov [qr_count],rcx
    mov rax,[r12+24]
    shl rax,4
    add rax,[current_loop_info_ptr]
    mov rdi,[rax]
    mov rdx,[rax+8]
    mov [qr_end_expr],rdx
    mov rax,[current_expr_type_ptr]
    cmp qword [rax+rdi*8],4
    je .no
    cmp qword [rax+rdx*8],4
    je .no
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    mov rax,[rax+8]
    test rax,rax
    js .no
    mov [qr_start],rax
    mov rdi,rdx
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    je qr_emit
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    mov rdx,[rax+8]
    cmp rdx,r8
    je .no
    cmp rdx,r9
    je .no
    call .integer_local
    jnc qr_emit
.no:
    xor eax,eax
    ret
.integer_local:
    mov rax,[current_symbol_scope_ptr]
    cmp qword [rax+rdx*8],0
    jne .bad
    mov rax,[current_symbol_type_ptr]
    cmp qword [rax+rdx*8],1
    ja .bad
    clc
    ret
.bad:
    stc
    ret

qr_emit:
    push rbx
    push r13
    push r14
    push r15
    mov rdi,[qr_start]
    call emit_mov_rax_imm64
    mov rdi,[r12+8]
    call emit_store_symbol
    mov rdi,[qr_end_expr]
    call emit_expr
    mov rdi,[qr_start]
    call emit_mov_rcx_imm64
    call emit_cmp_rcx_rax
    call emit_jge_placeholder
    mov r15,rax
    mov rdi,[r12+8]
    call emit_store_symbol
    ; r8 = end, r9 = sum of prefixes
    lea rdi,[qr_init]
    mov esi,qr_div-qr_init
    call write_template
    xor ebx,ebx
    xor r13d,r13d
.next:
    mov rdi,[qr_terms+rbx*8]
    call emit_mov_rcx_imm64
    mov rcx,[qr_terms+rbx*8]
    mov r8,[qr_start]
    xor r9d,r9d
    cmp qword [qr_ops+rbx*8],OP_DIV
    jne .mod
    call qr_div
    lea rdi,[qr_div]
    mov esi,qr_div_end-qr_div
    jmp .write
.mod:
    call qr_mod
    lea rdi,[qr_mod]
    mov esi,qr_mod_end-qr_mod
.write:
    sub r13,r9
    call write_template
    inc rbx
    cmp rbx,[qr_count]
    jb .next
    mov rdi,[qr_acc]
    call emit_load_symbol
    mov rdi,r13
    call emit_mov_rcx_imm64
    call emit_add_rax_rcx
    lea rdi,[qr_finish]
    mov esi,qr_finish_end-qr_finish
    call write_template
    mov rdi,[qr_acc]
    call emit_store_symbol
    call get_current_offset
    mov rsi,rax
    mov rdi,r15
    call patch_rel32_at_offset
    pop r15
    pop r14
    pop r13
    pop rbx
    mov eax,1
    ret

; n = q*d + r. F(n,d) = d*T(q) + q*r, T(x)=x*(x-1)/2.
; The 128-bit intermediate preserves bit 64 before division by two.
%macro QR_PREFIX 0
    mov rax,r8
    xor edx,edx
    div rcx
    imul rdx,rax
    mov r10,rdx
    lea r11,[rax-1]
    mul r11
    shrd rax,rdx,1
    imul rax,rcx
    add rax,r10
%endmacro
qr_init:
    mov r8,rax
    xor r9d,r9d
qr_div:
    QR_PREFIX
    add r9,rax
qr_div_end:
    ret
qr_mod:
    QR_PREFIX
    imul rax,rcx
    sub r9,rax
    mov rax,r8
    lea r11,[rax-1]
    mul r11
    shrd rax,rdx,1
    add r9,rax
qr_mod_end:
    ret
qr_finish:
    add rax,r9
qr_finish_end:
