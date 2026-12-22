; Prefix summaries for pure unary folds. root is a pointer to the original
; assignment statement. The summary is published only after checking every
; read of the transition. No user names or numerical workloads are assumed.
section .bss
prefix_root resq 512
prefix_bias resq 512
prefix_index resq 512
prefix_step resq 512
section .text
prefix_analyze:
    mov rax,[current_param_starts_ptr]
    mov rcx,[rax+rbx*8]
    mov rax,[current_param_slots_ptr]
    mov rcx,[rax+rcx*8]           ; bound symbol
    mov rdi,r13
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_RETURN
    je .wrapper
    cmp qword [rax],STMT_ASSIGN
    jne .no
    mov r8,rax
    mov r9,[rax+8]                ; accumulator
    cmp r9,rcx
    je .no
    mov rdi,[rax+16]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    mov rdi,[r8+32]
    cmp rdi,-1
    je .no
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_FOR
    jne .no
    mov r10,[rax+8]
    cmp r10,r9
    je .no
    cmp r10,rcx
    je .no
    mov r11,[rax+16]
    cmp r11,-1
    je .no
    mov rdx,[rax+24]
    shl rdx,4
    add rdx,[current_loop_info_ptr]
    mov rdi,[rax+32]
    cmp rdi,-1
    je .no
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_RETURN
    jne .no
    cmp qword [rax+32],-1
    jne .no
    mov rdi,[rax+8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    cmp [rax+8],r9
    jne .no
    mov rdi,[rdx]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    cmp qword [rax+8],0
    jne .no
    mov rdi,[rdx+8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    cmp [rax+8],rcx
    jne .no
    mov rdi,r11
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_ASSIGN
    jne .no
    cmp [rax+8],r9
    jne .no
    cmp qword [rax+32],-1
    jne .no
    mov r11,[rax+16]
    mov rdi,r11
    call .independent
    test eax,eax
    jz .no
    mov [prefix_root+rbx*8],r8
    mov [prefix_index+rbx*8],r10
    mov [prefix_step+rbx*8],r11
    mov qword [prefix_bias+rbx*8],0
.no:
    ret
.independent:
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    je .yes
    cmp qword [rax],EXPR_VARIABLE
    je .read
    cmp qword [rax],EXPR_BINARY
    jne .reject
    push qword [rax+24]
    mov rdi,[rax+16]
    call .independent
    pop rdi
    test eax,eax
    jnz .independent
    ret
.read:
    cmp [rax+8],r9
    je .yes
    cmp [rax+8],r10
    je .yes
.reject:
    xor eax,eax
    ret
.yes:
    mov eax,1
    ret
.wrapper:
    ; Propagate through return f(n) [+ literal]. Cache the unbiased value.
    cmp qword [rax+32],-1
    jne .no
    xor r8d,r8d
    mov rdi,[rax+8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_BINARY
    jne .call
    cmp qword [rax+8],OP_ADD
    jne .no
    mov rdi,[rax+24]
    mov rdx,[rax+16]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    mov r8,[rax+8]
    mov rdi,rdx
    call get_expr_ptr_codegen
.call:
    cmp qword [rax],EXPR_CALL
    jne .no
    cmp qword [rax+24],1
    jne .no
    mov r9,[rax+8]
    cmp r9,rbx
    jae .no
    cmp qword [prefix_root+r9*8],0
    je .no
    mov rdi,[rax+16]
    mov rax,[current_call_args_ptr]
    mov rdi,[rax+rdi*8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    cmp [rax+8],rcx
    jne .no
    add r8,[prefix_bias+r9*8]
    mov [prefix_bias+rbx*8],r8
    mov rax,[prefix_root+r9*8]
    mov [prefix_root+rbx*8],rax
    mov rax,[prefix_step+r9*8]
    mov [prefix_step+rbx*8],rax
    mov rax,[prefix_index+r9*8]
    mov [prefix_index+rbx*8],rax
    ret

; Enter from emit_loop_call with the evaluated bound in rcx, cache in r11.
; compute_frame_size reserves unique slots for every symbol, including those
; of earlier functions. These two slots are private scratch in this caller.
emit_prefix_call:
    call emit_prefix_body
    pop r12
    pop rbx
    ret

emit_prefix_body:
    push r13
    push r14
    push r15
    mov rax,[prefix_root+rbx*8]
    mov r13,[rax+8]
    mov r14,[prefix_index+rbx*8]
    mov rdi,[rax+16]
    call get_expr_ptr_codegen
    mov rdi,[rax+8]
    call emit_mov_rax_imm64
    lea rdi,[prefix_resume]
    mov esi,prefix_test-prefix_resume
    call write_template
    mov rdi,r13
    call emit_store_symbol
    call emit_mov_rax_rdx
    mov rdi,r14
    call emit_store_symbol
    call get_current_offset
    mov r15,rax
    mov rdi,r14
    call emit_load_symbol
    call emit_cache_address
    lea rdi,[prefix_test]
    mov esi,prefix_save-prefix_test
    call write_template
    call emit_jge_placeholder
    push rax
    mov rdi,[prefix_step+rbx*8]
    call emit_expr
    mov rdi,r13
    call emit_store_symbol
    mov rdi,r14
    mov esi,OP_ADD
    mov edx,1
    call emit_compound_assign_imm
    call emit_jmp_placeholder
    mov rdi,rax
    mov rsi,r15
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi,rax
    pop rdi
    call patch_rel32_at_offset
    mov rdi,r13
    call emit_load_symbol
    lea rdi,[prefix_save]
    mov esi,prefix_end-prefix_save
    call write_template
    mov rdi,[prefix_bias+rbx*8]
    test rdi,rdi
    jz .done
    call emit_mov_rcx_imm64
    call emit_add_rax_rcx
.done:
    pop r15
    pop r14
    pop r13
    ret

prefix_resume:
    xor edx,edx
    test rcx,rcx
    cmovs rcx,rdx
    cmp byte [r11],0
    je .restart
    cmp rcx,[r11+8]
    jl .restart
    mov rdx,[r11+8]
    mov rax,[r11+40]
.restart:
    mov [r11+8],rcx
prefix_test:
    cmp rax,[r11+8]
prefix_save:
    mov [r11+40],rax
    mov byte [r11],1
prefix_end:
