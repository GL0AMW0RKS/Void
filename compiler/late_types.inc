; A caller may occur after both its callee and a forwarding function.
; Propagate only unknown variable types along existing call edges. Do not
; treat external symbols as owning entries in the local parameter slot pool.
resolve_forward_types:
    push rbx
    push r12
    push r13
    push r14
    push r15
.pass:
    xor r15d,r15d
    xor ebx,ebx
.node:
    cmp rbx,[expr_count]
    jae .again
    mov rdi,rbx
    call get_expr_ptr
    cmp qword [rax],EXPR_CALL
    jne .next
    mov rcx,[rax+8]
    cmp byte [function_external+rcx],0
    jne .next
    mov r12,[function_param_starts+rcx*8]
    mov r13,[rax+16]
    mov r14,[rax+24]
    cmp r14,[function_param_counts+rcx*8]
    jne .next
.arg:
    test r14,r14
    jz .next
    dec r14
    lea rcx,[r13+r14]
    mov rdi,[call_arg_pool+rcx*8]
    call get_expr_ptr
    cmp qword [rax],EXPR_VARIABLE
    jne .arg
    mov rcx,[rax+8]
    mov rdx,[symbol_type+rcx*8]
    test rdx,rdx
    jz .arg
    lea rcx,[r12+r14]
    mov rcx,[function_param_slot_pool+rcx*8]
    cmp rcx,[symbol_count]
    jae .arg
    cmp qword [symbol_type+rcx*8],0
    jne .arg
    mov [symbol_type+rcx*8],rdx
    inc r15
    jmp .arg
.next:
    inc rbx
    jmp .node
.again:
    test r15,r15
    jnz .pass
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
