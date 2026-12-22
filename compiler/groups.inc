; For a positive period p, i/p is constant on [k*p,(k+1)*p).
; Repeated addition in the ring Z/(2^64) equals one multiplication.
; Accept only a single local reduction with invariant local bounds and a
; verified pure unary callee. Negative periods reverse the quotient sequence.
section .bss
table_function resq 1
table_loop resq 1
table_data resq 1
group_loop resq 1
fold_table_jump resq 1
fold_table_used resb 1
alignb 8
fast_exit resq 1
fold_context resq 1
fold_budget resq 1
fold_iteration resq 1
fold_value resq 1
group_total resq 1
group_bound resq 1
group_period resq 1
group_offset resq 1
section .text
try_grouped_fold:
    mov rcx,[memo_cache_target]
    cmp rcx,-1
    je .no
    mov rax,[current_param_counts_ptr]
    cmp qword [rax+rcx*8],1
    jne .no
    mov r8,[r12+8]                  ; induction variable
    mov rdi,[r12+16]
    cmp rdi,-1
    je .no
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_ASSIGN
    jne .no
    cmp qword [rax+32],-1
    jne .no
    mov r9,[rax+8]
    cmp r8,r9
    je .no
    mov [group_total],r9
    mov rdi,[rax+16]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_BINARY
    jne .no
    cmp qword [rax+8],OP_ADD
    jne .no
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    cmp [rax+8],r9
    jne .no
    mov rdi,rdx
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_CALL
    jne .no
    cmp [rax+8],rcx
    jne .no
    cmp qword [rax+24],1
    jne .no
    mov rdi,[rax+16]
    mov rax,[current_call_args_ptr]
    mov rdi,[rax+rdi*8]
    call get_expr_ptr_codegen
    mov qword [group_offset],0
    cmp qword [rax],EXPR_BINARY
    jne .no
    cmp qword [rax+8],OP_ADD
    jne .division
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    mov rdi,[rax+8]
    mov [group_offset],rdi
    mov rdi,rdx
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_BINARY
    jne .no
.division:
    cmp qword [rax+8],OP_DIV
    jne .no
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .no
    cmp [rax+8],r8
    jne .no
    mov rdi,rdx
    call .invariant
    jc .no
    mov [group_period],rdx
    mov rax,[r12+24]
    shl rax,4
    add rax,[current_loop_info_ptr]
    mov rdi,[rax]
    mov r10,[rax+8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
    cmp qword [rax+8],0
    jne .no
    mov rdi,r10
    call .invariant
    jc .no
    mov [group_bound],rdx
    mov rdx,r8
    call .local
    jc .no
    mov rdx,r9
    call .local
    jnc emit_grouped_fold
.no:
    xor eax,eax
    ret
.invariant:
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .bad
    mov rdx,[rax+8]
    cmp rdx,r8
    je .bad
    cmp rdx,r9
    je .bad
.local:
    mov rax,[current_symbol_owner_ptr]
    mov rdi,[current_codegen_function]
    inc rdi
    cmp [rax+rdx*8],rdi
    jne .bad
    mov rax,[current_symbol_type_ptr]
    cmp qword [rax+rdx*8],1
    ja .bad
    clc
    ret
.bad:
    stc
    ret

emit_grouped_fold:
    mov [group_loop],r12
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx,[memo_cache_target]
    mov r13,[r12+8]
    mov r12,[frame_size_bytes]
    neg r12
    sub r12,16
    call emit_cache_address
    call emit_xor_rax_rax
    mov rdi,r13
    call emit_store_symbol
    mov rdi,[group_bound]
    call emit_load_symbol
    lea rdi,[group_init]
    mov esi,group_stride-group_init
    call write_template
    mov rdi,[group_period]
    call emit_load_symbol
    lea rdi,[group_stride]
    mov esi,group_test-group_stride
    call write_template
    mov qword [fast_exit],-1
%ifndef VOID_DISABLE_SEED
    call emit_fold_seed
%endif
    mov rdi,[group_offset]
    call emit_mov_rcx_imm64
    call get_current_offset
    mov r14,rax
    mov rdi,r13
    call emit_load_symbol
    lea rdi,[group_test]
    mov esi,group_step-group_test
    call write_template
    call emit_jge_placeholder
    mov r15,rax
    lea rdi,[group_step]
    mov esi,group_weight-group_step
    call write_template
    cmp qword [prefix_root+rbx*8],0
    je .ordinary
    call emit_prefix_body
    jmp .weight
.ordinary:
    ; The pending next argument lives above the outgoing shadow area.
    mov edi,40
    call emit_sub_rsp_imm32
    mov rdi,rbx
    call emit_call_function_patch
    mov edi,40
    call emit_add_rsp_imm32
    call emit_cache_address
.weight:
    lea rdi,[group_weight]
    mov esi,group_add-group_weight
    call write_template
    mov rdi,[group_total]
    call emit_load_symbol
    call emit_add_rax_rcx
    mov rdi,[group_total]
    call emit_store_symbol
    mov rdi,r13
    call emit_load_symbol
    lea rdi,[group_add]
    mov esi,group_end-group_add
    call write_template
    mov rdi,r13
    call emit_store_symbol
    call emit_jmp_placeholder
    mov rdi,rax
    mov rsi,r14
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi,rax
    mov rdi,r15
    call patch_rel32_at_offset
    mov rdi,[fast_exit]
    cmp rdi,-1
    je .done
    call get_current_offset
    mov rsi,rax
    call patch_rel32_at_offset
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    mov eax,1
    ret

; The prefix cache uses only offsets 0,8,40 and returns with r11 restored.
group_init:
    mov [r11+24],rax
group_stride:
    mov [r11+32],rax
group_test:
    cmp rax,[r11+24]
group_step:
    mov r8,[r11+24]
    sub r8,rax
    mov r9,[r11+32]
    test r9,r9
    jnz .nonzero
    cqo
    idiv r9                      ; preserve the original divide-by-zero trap
.nonzero:
    mov rdx,r9
    sar rdx,63
    xor r9,rdx
    sub r9,rdx                   ; unsigned abs(p), including INT_MIN
    cmp r8,r9
    cmova r8,r9
    mov [r11+16],r8
    or rdx,1
    add rdx,rcx
    push rdx                     ; next argument; prefix step cannot call
group_weight:
    imul rax,[r11+16]
    mov rcx,rax
group_add:
    pop rcx
    add rax,[r11+16]
group_end:

; Evaluate a fixed prefix with the same integer constant evaluator used by
; ordinary constant folding. Never emit a partial result. Invalid arithmetic,
; unsupported expressions or the module-wide visit limit leave it dynamic.
emit_fold_seed:
    mov rax,[prefix_root+rbx*8]
    test rax,rax
    jz .done
    cmp qword [group_offset],0
    jle .done
    mov rdi,[rax+16]
    call get_expr_ptr_codegen
    mov rax,[rax+8]
    mov [fold_value],rax
    mov qword [fold_iteration],0
    mov [fold_context],rbx
.next:
    mov rdi,[prefix_step+rbx*8]
    call try_const_expr
    test eax,eax
    jz .clear
    mov [fold_value],rdx
    inc qword [fold_iteration]
    mov rax,[fold_iteration]
    cmp rax,[group_offset]
    jb .next
    mov rdi,rax
    call emit_mov_rcx_imm64
    mov rdi,[fold_value]
    call emit_mov_rax_imm64
    lea rdi,[.seed]
    mov esi,.end-.seed
    call write_template
    mov qword [fold_context],-1       ; subsequent iterations are dynamic
    call emit_ascending_fold
.clear:
    mov qword [fold_context],-1
.done:
    ret
.seed:
    mov [r11+8],rcx
    mov [r11+40],rax
    mov byte [r11],1
.end:

; On a positive, non-wrapping sequence the next fold extends by exactly
; one step. Peel the first result, then run a single transition per group.
; Guard failure enters the general signed implementation with the seed intact.
emit_ascending_fold:
    mov rdi,[group_total]
    call emit_load_symbol
    lea rdi,[asc_guard]
    mov esi,asc_update-asc_guard
    call write_template
    call emit_jz_placeholder
    push rax
    mov qword [fold_table_jump],-1
%ifndef VOID_DISABLE_TABLE
    call emit_fold_table
%endif
    ; rcx = initial index, rax = accumulator
    mov rax,[prefix_root+rbx*8]
    mov rdi,[rax+8]
    call emit_store_symbol
    call emit_mov_rax_rcx_reg
    mov rdi,[prefix_index+rbx*8]
    call emit_store_symbol
    call get_current_offset
    mov r14,rax
    mov rax,[prefix_root+rbx*8]
    mov rdi,[rax+8]
    call emit_load_symbol
    mov rdi,[prefix_bias+rbx*8]
    test rdi,rdi
    jz .weight
    call emit_mov_rcx_imm64
    call emit_add_rax_rcx
.weight:
    lea rdi,[asc_update]
    mov esi,asc_finish-asc_update
    call write_template
    call emit_jz_placeholder
    mov r15,rax
    mov rdi,[prefix_step+rbx*8]
    call emit_expr
    mov rax,[prefix_root+rbx*8]
    mov rdi,[rax+8]
    call emit_store_symbol
    mov rdi,[prefix_index+rbx*8]
    mov esi,OP_ADD
    mov edx,1
    call emit_compound_assign_imm
    call emit_cache_address
    call emit_jmp_placeholder
    mov rdi,rax
    mov rsi,r14
    call patch_rel32_at_offset
    call get_current_offset
    mov rdi,r15
    mov rsi,rax
    call patch_rel32_at_offset
    mov rdi,[fold_table_jump]
    cmp rdi,-1
    je .finish
    call get_current_offset
    mov rsi,rax
    call patch_rel32_at_offset
.finish:
    lea rdi,[asc_finish]
    mov esi,asc_end-asc_finish
    call write_template
    mov rdi,[group_total]
    call emit_store_symbol
    mov rdi,[group_bound]
    call emit_load_symbol
    mov rdi,r13
    call emit_store_symbol
    call emit_jmp_placeholder
    mov [fast_exit],rax
    call get_current_offset
    mov rsi,rax
    pop rdi
    jmp patch_rel32_at_offset

asc_guard:
    mov [r11+16],rax
    mov rax,[r11+40]
    cmp qword [r11+32],0
    jle .slow
    mov rdx,[r11+24]
    test rdx,rdx
    jle .slow
    add rdx,rcx
    jo .slow
    test rcx,rcx                   ; seed offset strictly positive, ZF=0
    jmp .ready
.slow:
    xor edx,edx                    ; ZF=1
.ready:
asc_update:
    mov rcx,[r11+32]
    cmp rcx,[r11+24]
    cmovg rcx,[r11+24]
    imul rax,rcx
    add [r11+16],rax
    sub [r11+24],rcx
asc_finish:
    mov rax,[r11+16]
asc_end:

; Bounded materialization: one 4097-word prefix-sum table per module.
; P[0]=0, P[t+1]=P[t]+f(offset+t). For count=q*p+r the answer is
; total + p*P[q] + r*(P[q+1]-P[q]). All arithmetic wraps at 64 bits.
; Never speculate a trap: if any step fails, discard the entire candidate.
emit_fold_table:
    cmp byte [fold_table_used],0
    jne .done
    call get_rodata_offset
    cmp rax,524288-4097*8
    ja .done
    mov [fold_context],rbx
    mov r14,[rodata_buffer_ptr]
    mov qword [r14],0
    xor r15d,r15d
.next:
    mov rax,[fold_value]
    add rax,[prefix_bias+rbx*8]
    add rax,[r14+r15*8]
    inc r15
    mov [r14+r15*8],rax
    cmp r15,4096
    je .publish
    mov rdi,[prefix_step+rbx*8]
    call try_const_expr
    test eax,eax
    jz .discard
    mov [fold_value],rdx
    inc qword [fold_iteration]
    jmp .next
.discard:
    mov qword [fold_context],-1
.done:
    ret
.publish:
    mov qword [fold_context],-1
    mov byte [fold_table_used],1
    lea rdi,[table_guard]
    mov esi,table_read-table_guard
    call write_template
    call emit_jge_placeholder
    mov r14,rax
    call get_rodata_offset
    mov rdi,rax
    mov [table_data],rax
    call check_table_entry
    mov rdi,[table_data]
    add qword [rodata_buffer_ptr],4097*8
    call emit_mov_rcx_imm64_patch
    lea rdi,[table_read]
    mov esi,table_restore-table_read
    call write_template
    call emit_jmp_placeholder
    mov [fold_table_jump],rax
    call get_current_offset
    mov rdi,r14
    mov rsi,rax
    call patch_rel32_at_offset
    lea rdi,[table_restore]
    mov esi,table_end-table_restore
    jmp write_template
table_guard:
    mov rax,[r11+24]
    xor edx,edx
    div qword [r11+32]
    cmp rax,4096
table_read:
    mov r8,[rcx+rax*8]
    mov r9,[rcx+rax*8+8]
    sub r9,r8
    imul r9,rdx
    imul r8,[r11+32]
    add r9,r8
    add [r11+16],r9
table_restore:
    mov rcx,[r11+8]
    mov rax,[r11+40]
table_end:

; Bypass frame construction only when the complete observable function is
; a zero-initialized reduction over (count, period), followed by its return.
check_table_entry:
    mov rcx,[current_codegen_function]
    mov rax,[current_param_counts_ptr]
    cmp qword [rax+rcx*8],2
    jne .done
    mov rax,[current_param_starts_ptr]
    mov rdx,[rax+rcx*8]
    mov rax,[current_param_slots_ptr]
    mov rdi,[rax+rdx*8]
    cmp rdi,[group_bound]
    jne .done
    mov rdi,[rax+rdx*8+8]
    cmp rdi,[group_period]
    jne .done
    mov rax,[current_function_bodies_ptr]
    mov rdi,[rax+rcx*8]
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_ASSIGN
    jne .done
    mov rdx,[group_total]
    cmp [rax+8],rdx
    jne .done
    mov rdi,[rax+16]
    mov rcx,[rax+32]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .done
    cmp qword [rax+8],0
    jne .done
    cmp rcx,-1
    je .done
    mov rdi,rcx
    call get_stmt_ptr_codegen
    cmp rax,[group_loop]
    jne .done
    mov rdi,[rax+32]
    cmp rdi,-1
    je .done
    call get_stmt_ptr_codegen
    cmp qword [rax],STMT_RETURN
    jne .done
    cmp qword [rax+32],-1
    jne .done
    mov rdi,[rax+8]
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    jne .done
    cmp [rax+8],rdx
    jne .done
    mov qword [table_loop],1
.done:
    ret

emit_table_entry:
    cmp qword [table_loop],0
    je .done
    call get_current_offset
    mov [table_function],rbx
    xchg rax,[function_offsets+rbx*8]
    push rax
    lea rdi,[entry_guard]
    mov esi,entry_address-entry_guard
    call write_template
    mov rdi,[table_data]
    call emit_mov_rcx_imm64_patch
    lea rdi,[entry_value]
    mov esi,entry_end-entry_value
    call write_template
    call emit_jmp_placeholder
    mov rdi,rax
    pop rsi
    call patch_rel32_at_offset
.done:
    ret
entry_guard:
    mov r8,rdx
    mov rax,rcx
    or rax,rdx
    shr rax,32
    jnz entry_slow
    test edx,edx
    jz entry_slow
    mov eax,ecx
    xor edx,edx
    div r8d
    cmp eax,4096
    jae entry_slow
entry_address:
    times 10 nop                   ; emit_mov_rcx_imm64_patch
entry_value:
    mov r9,[rcx+rax*8]
    mov rax,[rcx+rax*8+8]
    sub rax,r9
    imul r8,r9
    imul rax,rdx
    add rax,r8
    ret
entry_slow:
    mov rdx,r8
entry_end:
