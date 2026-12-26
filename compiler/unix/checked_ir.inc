; Private, versioned transport for the native assembly backends. No host
; pointers. Emit only populated pool entries, prefixed by a byte count.
section .bss
vir_storage resb 2097152
section .text
%macro vir_pool 3
    mov rcx,[%2]
    imul rcx,%3
    mov rax,rcx
    stosq
    lea rsi,[%1]
    rep movsb
%endmacro
ux_checked_ir:
    mov rax,[rdi+PROG_TOP_STATEMENT]
    lea rdi,[vir_storage]
    mov dword [rdi],'VIR2'
    add rdi,4
    stosq
    vir_pool function_name_storage,function_count,64
    vir_pool function_external,function_count,1
    vir_pool function_body_indices,function_count,8
    vir_pool function_param_starts,function_count,8
    vir_pool function_param_counts,function_count,8
    vir_pool function_return_type,function_count,8
    vir_pool function_param_slot_pool,function_param_pool_count,8
    vir_pool symbol_type,symbol_count,8
    vir_pool symbol_owner,symbol_count,8
    vir_pool checked_program_statements,statement_count,40
    lea r8,[rdi+8]
    vir_pool checked_program_expr_nodes,expr_count,32
    lea r9,[checked_program_string_storage]
.nodes:
    cmp r8,rdi
    jae .done
    cmp qword [r8],EXPR_STRING
    jne .next
    sub [r8+8],r9
.next:
    add r8,32
    jmp .nodes
.done:
    vir_pool expr_type,expr_count,8
    vir_pool call_arg_pool,call_arg_count,8
    vir_pool loop_info_pool,loop_info_count,16
    vir_pool checked_program_print_items,print_item_count,8
    vir_pool array_item_pool,array_item_count,8
    vir_pool checked_program_string_storage,string_storage_offset,1
    vir_pool foreign_types,function_count,12
    vir_pool struct_field_start,struct_count,8
    vir_pool struct_field_count,struct_count,8
    vir_pool struct_field_types,struct_total_fields,8
    lea rax,[vir_storage]
    mov rdx,rdi
    sub rdx,rax
    ret
%undef vir_pool
