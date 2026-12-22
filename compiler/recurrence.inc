; Recognize a two-lag homogeneous integer recurrence after the effect check.
; Front end contract: if n < 2 { return n | literal }; return linear terms.
section .bss
rec_shared_unit resq 1
rec_coeff resq 2
rec_base resq 1
rec_identity resb 1
section .text
try_recurrence:
    mov rdi,r13
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_IF
    jne .reject
    cmp qword [rax+24],-1
    jne .reject
    mov r8,[rax+16]
    mov r9,[rax+32]
    cmp r8,-1
    je .reject
    cmp r9,-1
    je .reject
    mov rdi,[rax+8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_BINARY
    jne .reject
    cmp qword [rax+8],OP_LT
    jne .reject
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .reject
    mov rdi,rdx
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .reject
    cmp qword [rax+8],2
    jne .reject
    mov rdi,r8
    call .only_return
    test rax,rax
    jz .reject
    mov qword [rec_base],0
    mov byte [rec_identity],1
    cmp qword [rax],EXPR_VARIABLE
    je .step
    cmp qword [rax],EXPR_NUMBER
    jne .reject
    mov byte [rec_identity],0
    mov rdx,[rax+8]
    mov [rec_base],rdx
.step:
    mov rdi,r9
    call .only_return
    test rax,rax
    jz .reject
    mov qword [rec_coeff],0
    mov qword [rec_coeff+8],0
    mov esi,1
    call rec_collect
    test eax,eax
    jz .reject
    cmp byte [rec_identity],1
    jne .generic
    cmp qword [rec_coeff],1
    jne .generic
    cmp qword [rec_coeff+8],1
    jne .generic
    ; Share the read-only seed table and implementation within this image.
    call get_current_offset
    cmp qword [rec_shared_unit],-1
    je .first_unit
    mov rdi,[rec_shared_unit]
    sub rdi,rax
    sub edi,5
    mov al,0xe9
    call write_byte
    call write_dword
    mov eax,1
    ret
.first_unit:
    mov [rec_shared_unit],rax
    lea rdi,[rec_unit]
    mov esi,rec_unit_end-rec_unit
    call write_template
    mov eax,1
    ret
.generic:
    ; Patch only literals inside the copied template.
    push qword [code_buffer_ptr]
    lea rdi,[rec_start]
    mov esi,rec_end-rec_start
    call write_template
    pop rdx
    mov rax,[rec_coeff]
    mov [rdx+rec_a-rec_start],rax
    mov rax,[rec_coeff+8]
    mov [rdx+rec_b-rec_start],rax
    mov rax,[rec_base]
    mov [rdx+rec_constant-rec_start],rax
    mov al,[rec_identity]
    mov [rdx+rec_mode-rec_start],al
    mov eax,1
    ret
.only_return:
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_RETURN
    jne .reject
    cmp qword [rax+32],-1
    jne .reject
    mov rdi,[rax+8]
    jmp get_expr_ptr_codegen
.reject:
    xor eax,eax
    ret

; rax = checked node, rsi = scale of this subtree in Z/(2^64).
rec_collect:
    cmp qword [rax],EXPR_CALL
    je .lag
    cmp qword [rax],EXPR_BINARY
    jne .no
    mov rcx,[rax+8]
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    call get_expr_ptr_codegen
    cmp rcx,OP_MUL
    je .scale
    cmp rcx,OP_ADD
    je .sum
    cmp rcx,OP_SUB
    jne .no
.sum:
    push rdx
    push rsi
    push rcx
    call rec_collect
    pop rcx
    pop rsi
    pop rdi
    test eax,eax
    jz .no
    cmp rcx,OP_SUB
    jne .right
    neg rsi
.right:
    call get_expr_ptr_codegen
    jmp rec_collect
.scale:
    mov rdi,rdx
    cmp qword [rax],EXPR_NUMBER
    je .left_literal
    mov rcx,rax
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    imul rsi,[rax+8]
    mov rax,rcx
    jmp rec_collect
.left_literal:
    imul rsi,[rax+8]
    jmp .right
.lag:
    mov rcx,[current_call_args_ptr]
    mov rdx,[rax+16]
    mov rdi,[rcx+rdx*8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_BINARY
    jne .no
    cmp qword [rax+8],OP_SUB
    jne .no
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    mov rdi,rdx
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    mov rcx,[rax+8]
    dec rcx
    cmp rcx,1
    ja .no
    add [rec_coeff+rcx*8],rsi
    mov eax,1
    ret
.no:
    xor eax,eax
    ret

; For prefix k, rax + rdx*x = x^k modulo x^2 - A*x - B.
; Square for the next bit, then multiply by x if that bit is set.
; Coefficients wrap exactly like the scalar integer operations.
rec_start:
    mov r8b,0
rec_mode equ $-1
    mov r9,strict qword 0
rec_constant equ $-8
    cmp rcx,2
    jge rec_positive
    mov rax,rcx
    test r8b,r8b
    cmovz rax,r9
    ret
rec_positive:
    push r8
    push r9
    mov r8,strict qword 0
rec_a equ $-8
    mov r9,strict qword 0
rec_b equ $-8
    bsr r10,rcx
    mov r11,rcx
    mov ecx,63
    sub ecx,r10d
    shl r11,cl
    xor eax,eax
    mov edx,1
.loop:
    add r11,r11
    mov rcx,rdx
    imul rcx,r8
    add rcx,rax
    add rcx,rax
    imul rcx,rdx
    imul rax,rax
    imul rdx,rdx
    imul rdx,r9
    add rax,rdx
    mov rdx,rcx
    test r11,r11
    jns .next
    imul rdx,r8
    add rdx,rax
    mov rax,rcx
    imul rax,r9
.next:
    dec r10d
    jnz .loop
    pop r9
    pop r8
    test r8b,r8b
    jnz .identity
    add rax,rdx
    imul rax,r9
    ret
.identity:
    mov rax,rdx
    ret
rec_end:

; Unit coefficients. Split the exponent into bytes. Table j holds
; x^(digit * 256^j) = u+v*x for each digit. Combining two such powers
; uses four independent multiplies since x^2=x+1. Stop at the highest nonzero byte.
rec_unit:
    mov rax,rcx
    test rcx,rcx
    js .return
    lea r11,[rel rec_seeds]
    movzx edx,cl
    shl edx,4
    mov rax,[r11+rdx+8]
    shr rcx,8
    jz .return
    mov r8,[r11+rdx]
.loop:
    add r11,4096
    movzx edx,cl
    shl edx,4
    mov r9,[r11+rdx]
    mov r10,[r11+rdx+8]
    lea rdx,[r8+rax]
    imul rdx,r10
    imul r10,rax
    imul rax,r9
    imul r8,r9
    add rax,rdx
    add r8,r10
    shr rcx,8
    jnz .loop
.return:
    ret

; Build the constant basis at assembly time with wrapping 64-bit arithmetic.
rec_seeds:
%assign basis_u 0
%assign basis_v 1
%rep 8
%assign rec_u 1
%assign rec_v 0
%rep 256
    dq rec_u,rec_v
%assign rec_next rec_u*basis_u + rec_v*basis_v
%assign rec_v (rec_u+rec_v)*basis_v + rec_v*basis_u
%assign rec_u rec_next
%endrep
%assign basis_u rec_u
%assign basis_v rec_v
%endrep
%undef rec_next
%undef rec_u
%undef rec_v
%undef basis_u
%undef basis_v
rec_unit_end:
