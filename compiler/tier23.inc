; ---------------------------------------------------------------------------
; compiler/tier23.inc — Win64 3-Tier Unified Memory Architecture (Tier 2 + 3)
;
; Tier 1: Compile-time static flat SoA arena (compiler/state/native_layout.inc)
; Tier 2: Goose-style compiler-managed scoped region stack (256 KiB virtual
;         zero-tail arena) with static escape analysis, O(1) watermark rewind
;         on scalar return, and sliding/slab return promotion on string /
;         all-scalar struct return. Zero overhead on non-allocating functions.
; Tier 3: Size-class slab & O(1) free-list allocator (4 MiB virtual zero-tail
;         arena, 16 power-of-two bins 16B..512KiB) with double-free-safe
;         `free(x)` and automatic old-buffer recycling on `vec` `push` growth.
; ---------------------------------------------------------------------------

extern function_return_type, struct_field_start, struct_field_count, struct_field_types

%define EXPR_FREE              42
%ifndef TYPE_STRING
%define TYPE_STRING            2
%endif
%ifndef TYPE_VEC
%define TYPE_VEC               8
%endif

%define RT_INT_SLAB_ALLOC      16
%define RT_INT_SLAB_FREE       17
%define RT_INT_VEC_FREE        18
%define RT_INT_REGION_ALLOC    19
%define RT_INT_REGION_MARK     20
%define RT_INT_REGION_RESTORE  21
%define RT_INT_REGION_PROMOTE  22
%define RT_INT_STRCAT_T2       23
%define RT_INT_STRCAT_T3       24

%define T23_REGION_SIZE        262144
%define T23_SLAB_SIZE          4194304
%define T23_CTL_BYTES          160

section .bss
    t23_used           resb 1
    t23_any_region_fn  resb 1
    t23_has_alloc      resb 1
    t23_has_escape     resb 1
    t23_fn_mode        resb 512
    t23_mark_disp      resq 1
    t23_ctl_off        resq 1
    t23_tpl_base       resq 1
    t23_scan_budget    resq 1

section .text

; ---------------------------------------------------------------------------
; Static escape & allocation analyzer across all defined functions
; ---------------------------------------------------------------------------
t23_analyze_program:
    push rbx
    push r12
    push r13
    push r14

    mov byte [t23_used], 0
    mov byte [t23_any_region_fn], 0
    lea rdi, [t23_fn_mode]
    mov ecx, 512
    xor eax, eax
    rep stosb

    ; Dedicated frame slot right below all symbol slots: -((symbol_count + 1) * 8)
    mov rax, [current_symbol_count]
    inc rax
    shl rax, 3
    neg rax
    mov [t23_mark_disp], rax

    xor rbx, rbx                        ; fn index
.fn_loop:
    cmp rbx, [current_function_count]
    jae .done
    cmp rbx, 512
    jae .done
    mov rax, [current_function_bodies_ptr]
    mov rdi, [rax + rbx*8]
    cmp rdi, -1
    je .next_fn

    mov byte [t23_has_alloc], 0
    mov byte [t23_has_escape], 0
    mov qword [t23_scan_budget], 16384
    xor esi, esi                        ; recursion depth = 0
    call t23_scan_stmts

    cmp byte [t23_has_alloc], 0
    je .next_fn
    cmp byte [t23_has_escape], 0
    jne .next_fn

    ; Classify return type of fn rbx
    lea rcx, [function_return_type]
    mov rax, [rcx + rbx*8]
    cmp rax, 0
    je .set_mode1
    cmp rax, 1                          ; TYPE_INT
    je .set_mode1
    cmp rax, 4                          ; TYPE_FLOAT
    je .set_mode1
    cmp rax, 5                          ; TYPE_RESULT
    je .set_mode1
    cmp rax, 2                          ; TYPE_STRING
    je .set_mode2
    cmp rax, 100                        ; TYPE_STRUCT_BASE
    jb .next_fn
    cmp rax, 200                        ; TYPE_ENUM_BASE
    jae .next_fn

    ; Struct return: eligible for mode 2 iff every field is scalar (INT=1 or FLOAT=4)
    sub rax, 100
    cmp rax, 64
    jae .next_fn
    lea rcx, [struct_field_start]
    mov r12, [rcx + rax*8]
    lea rcx, [struct_field_count]
    mov r13, [rcx + rax*8]
    lea r14, [struct_field_types]
    xor rcx, rcx
.chk_field:
    cmp rcx, r13
    jae .set_mode2
    mov rdx, r12
    add rdx, rcx
    mov rdx, [r14 + rdx*8]
    cmp rdx, 1
    je .field_ok
    cmp rdx, 4
    je .field_ok
    jmp .next_fn
.field_ok:
    inc rcx
    jmp .chk_field

.set_mode1:
    lea rcx, [t23_fn_mode]
    mov byte [rcx + rbx], 1
    mov byte [t23_any_region_fn], 1
    mov byte [t23_used], 1
    jmp .next_fn

.set_mode2:
    lea rcx, [t23_fn_mode]
    mov byte [rcx + rbx], 2
    mov byte [t23_any_region_fn], 1
    mov byte [t23_used], 1

.next_fn:
    inc rbx
    jmp .fn_loop

.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; rdi = stmt_idx, rsi = depth
t23_scan_stmts:
    cmp rsi, 96
    ja .bail_escape
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
.loop:
    cmp r12, 0
    jl .ret
    dec qword [t23_scan_budget]
    jle .s_escape_ret
    ; stmt ptr = current_stmt_array_ptr + r12 * 40
    mov rax, r12
    imul rax, 40
    add rax, [current_stmt_array_ptr]
    mov rcx, [rax]                      ; kind
    mov r8,  [rax + 8]
    mov r9,  [rax + 16]
    mov r10, [rax + 24]
    mov r12, [rax + 32]                 ; next

    cmp rcx, STMT_ASSIGN
    je .s_assign
    cmp rcx, STMT_PRINT
    je .s_print
    cmp rcx, STMT_WHILE
    je .s_while
    cmp rcx, STMT_IF
    je .s_if
    cmp rcx, STMT_CALL
    je .s_call
    cmp rcx, STMT_RETURN
    je .s_return
    cmp rcx, STMT_FOR
    je .s_for
    cmp rcx, STMT_BREAK
    je .ret
    cmp rcx, STMT_CONTINUE
    je .ret
    cmp rcx, STMT_INDEX_ASSIGN
    je .s_idx_assign
    cmp rcx, STMT_WRITE_FILE
    je .s_two_exprs
    cmp rcx, STMT_WRITE_BYTES
    je .s_two_exprs
    cmp rcx, STMT_EXPR
    je .s_one_expr
    cmp rcx, STMT_MEM_WRITE
    je .s_escape
    cmp rcx, STMT_DEREF_ASSIGN
    je .s_escape
    jmp .loop

.s_assign:
    ; Check if assigning non-scalar to global variable (symbol_scope[sym] != 0)
    mov rax, [current_symbol_scope_ptr]
    cmp qword [rax + r8*8], 0
    je .s_assign_rhs
    mov rax, [current_symbol_type_ptr]
    mov rdx, [rax + r8*8]
    cmp rdx, 0
    je .s_assign_rhs
    cmp rdx, 1
    je .s_assign_rhs
    cmp rdx, 4
    je .s_assign_rhs
    mov byte [t23_has_escape], 1
.s_assign_rhs:
    mov rdi, r9
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .loop

.s_print:
    ; r8 = start in print_items, r9 = count
    push r8
    push r9
.p_lp:
    cmp qword [rsp], 0
    jle .p_dn
    mov rax, [rsp + 8]
    mov rcx, [current_print_items_ptr]
    mov rdi, [rcx + rax*8]
    lea rsi, [r13 + 1]
    call t23_scan_expr
    inc qword [rsp + 8]
    dec qword [rsp]
    jmp .p_lp
.p_dn:
    add rsp, 16
    jmp .loop

.s_while:
    push r9
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_stmts
    jmp .loop

.s_if:
    push r10
    push r9
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_stmts
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_stmts
    jmp .loop

.s_call:
    ; r9 = start in call_args, r10 = count
    push r9
    push r10
.c_lp:
    cmp qword [rsp], 0
    jle .c_dn
    mov rax, [rsp + 8]
    mov rcx, [current_call_args_ptr]
    mov rdi, [rcx + rax*8]
    lea rsi, [r13 + 1]
    call t23_scan_expr
    inc qword [rsp + 8]
    dec qword [rsp]
    jmp .c_lp
.c_dn:
    add rsp, 16
    jmp .loop

.s_return:
    cmp r8, -1
    je .ret
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .ret

.s_for:
    ; r9 = body, r10 = loop_info index
    push r9
    mov rax, r10
    shl rax, 4
    add rax, [current_loop_info_ptr]
    push qword [rax + 8]
    mov rdi, [rax]
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_stmts
    jmp .loop

.s_idx_assign:
    ; Check if stored value r10 is non-scalar -> conservative escape
    cmp r10, 0
    jl .s_idx_scan
    mov rax, [current_expr_type_ptr]
    mov rdx, [rax + r10*8]
    cmp rdx, 1
    je .s_idx_scan
    cmp rdx, 4
    je .s_idx_scan
    mov byte [t23_has_escape], 1
.s_idx_scan:
    push r10
    push r9
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .loop

.s_two_exprs:
    push r9
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .loop

.s_one_expr:
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .loop

.s_escape:
    mov byte [t23_has_escape], 1
    jmp .loop

.s_escape_ret:
    mov byte [t23_has_escape], 1
.ret:
    pop r13
    pop r12
    ret

.bail_escape:
    mov byte [t23_has_escape], 1
    ret

; rdi = expr_idx, rsi = depth
t23_scan_expr:
    cmp rdi, 0
    jl .done
    cmp rsi, 96
    ja .escape_now
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi

    mov rax, r12
    shl rax, 5
    add rax, [current_expr_array_ptr]
    mov rcx, [rax]                      ; kind
    mov r8,  [rax + 8]
    mov r9,  [rax + 16]
    mov r10, [rax + 24]

    cmp rcx, EXPR_BINARY
    je .e_bin
    cmp rcx, EXPR_CALL
    je .e_call
    cmp rcx, EXPR_ARRAY
    je .e_arr
    cmp rcx, EXPR_TUPLE
    je .e_arr
    cmp rcx, EXPR_SLICE
    je .e_slice
    cmp rcx, EXPR_INT_TO_STR
    je .e_itos
    cmp rcx, EXPR_VEC_PUSH
    je .e_vpush
    cmp rcx, EXPR_CLOSURE
    je .e_esc
    cmp rcx, EXPR_INDIRECT_CALL
    je .e_esc
    cmp rcx, EXPR_DLL_CALL
    je .e_esc
    cmp rcx, EXPR_ADDR_OF
    je .e_esc
    cmp rcx, EXPR_TERNARY
    je .e_three
    cmp rcx, EXPR_INDEX
    je .e_two
    cmp rcx, EXPR_MAP_HAS
    je .e_two
    cmp rcx, EXPR_CHAR_AT
    je .e_two
    cmp rcx, EXPR_STR_FIND
    je .e_two
    cmp rcx, EXPR_MEM_READ
    je .e_two
    cmp rcx, EXPR_LEN
    je .e_one
    cmp rcx, EXPR_READ_FILE
    je .e_one
    cmp rcx, EXPR_ARGV
    je .e_one
    cmp rcx, EXPR_TO_FLOAT
    je .e_one
    cmp rcx, EXPR_TO_INT
    je .e_one
    cmp rcx, EXPR_SQRT
    je .e_one
    cmp rcx, EXPR_ABS
    je .e_one
    cmp rcx, EXPR_OK
    je .e_one
    cmp rcx, EXPR_ERR
    je .e_one
    cmp rcx, EXPR_IS_OK
    je .e_one
    cmp rcx, EXPR_ERR_CODE
    je .e_one
    cmp rcx, EXPR_TRY
    je .e_one
    cmp rcx, EXPR_VEC_NEW
    je .e_one
    cmp rcx, EXPR_VEC_POP
    je .e_one
    cmp rcx, EXPR_DEREF
    je .e_one
    cmp rcx, EXPR_DLL_LOAD
    je .e_one
    cmp rcx, EXPR_FREE
    je .e_one
    jmp .ret

.e_bin:
    cmp r8, OP_ADD
    jne .e_bin_kids
    mov rax, [current_expr_type_ptr]
    cmp qword [rax + r12*8], TYPE_STRING
    jne .e_bin_kids
    mov byte [t23_has_alloc], 1
.e_bin_kids:
    push r10
    mov rdi, r9
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .ret

.e_call:
    ; r8 = callee fn idx, r9 = arg_start, r10 = arg_count
    cmp r8, 0
    jl .e_call_args
    cmp r8, 512
    jae .e_call_args
    lea rcx, [function_return_type]
    mov rax, [rcx + r8*8]
    cmp rax, TYPE_STRING
    je .e_call_marks_alloc
    cmp rax, 100
    jb .e_call_args
    cmp rax, 200
    jae .e_call_args
.e_call_marks_alloc:
    mov byte [t23_has_alloc], 1
.e_call_args:
    push r9
    push r10
.ec_lp:
    cmp qword [rsp], 0
    jle .ec_dn
    mov rax, [rsp + 8]
    mov rcx, [current_call_args_ptr]
    mov rdi, [rcx + rax*8]
    lea rsi, [r13 + 1]
    call t23_scan_expr
    inc qword [rsp + 8]
    dec qword [rsp]
    jmp .ec_lp
.ec_dn:
    add rsp, 16
    jmp .ret

.e_arr:
    mov byte [t23_has_alloc], 1
    push r8
    push r9
.ea_lp:
    cmp qword [rsp], 0
    jle .ea_dn
    mov rax, [rsp + 8]
    mov rcx, [current_array_pool_ptr]
    mov rdi, [rcx + rax*8]
    lea rsi, [r13 + 1]
    call t23_scan_expr
    inc qword [rsp + 8]
    dec qword [rsp]
    jmp .ea_lp
.ea_dn:
    add rsp, 16
    jmp .ret

.e_slice:
    mov byte [t23_has_alloc], 1
    jmp .e_three

.e_itos:
    mov byte [t23_has_alloc], 1
    jmp .e_one

.e_vpush:
    ; If pushed element r9 is non-scalar, conservatively treat as escape
    cmp r9, 0
    jl .e_two
    mov rax, [current_expr_type_ptr]
    mov rdx, [rax + r9*8]
    cmp rdx, 1
    je .e_two
    cmp rdx, 4
    je .e_two
    mov byte [t23_has_escape], 1
    jmp .e_two

.e_esc:
    mov byte [t23_has_escape], 1
    jmp .ret

.e_three:
    push r10
    push r9
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .ret

.e_two:
    push r9
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr
    pop rdi
    lea rsi, [r13 + 1]
    call t23_scan_expr
    jmp .ret

.e_one:
    cmp r8, 0
    jl .ret
    mov rdi, r8
    lea rsi, [r13 + 1]
    call t23_scan_expr

.ret:
    pop r13
    pop r12
.done:
    ret

.escape_now:
    mov byte [t23_has_escape], 1
    ret

; ---------------------------------------------------------------------------
; Codegen hooks for rodata reservation, frame sizing, prologues, returns & allocs
; ---------------------------------------------------------------------------

t23_reserve_rodata:
    ; Align rodata_buffer_ptr to 16 bytes, then reserve T23_CTL_BYTES (160B)
    call get_rodata_offset
    mov rcx, rax
    add rax, 15
    and rax, -16
    mov rdx, rax
    sub rdx, rcx
    add [rodata_buffer_ptr], rdx
    mov [t23_ctl_off], rax
    add qword [rodata_buffer_ptr], T23_CTL_BYTES
    ; Zero the control block
    lea rdi, [rodata_buffer]
    add rdi, rax
    mov ecx, T23_CTL_BYTES
    xor eax, eax
    rep stosb
    ret

t23_adjust_frame_size:
    cmp byte [t23_any_region_fn], 0
    je .done
    mov rax, [current_symbol_count]
    inc rax
    shl rax, 3
    add rax, 32                         ; preserve full 32B Win64 shadow space below mark slot
    add rax, 15
    and rax, -16
    cmp rax, [frame_size_bytes]
    jbe .done
    mov [frame_size_bytes], rax
.done:
    ret

t23_in_active_region:
    mov rax, [current_codegen_function]
    cmp rax, 0
    jl .no
    cmp rax, 512
    jae .no
    lea rcx, [t23_fn_mode]
    movzx eax, byte [rcx + rax]
    ret
.no:
    xor eax, eax
    ret

; Emits Tier-2 region frame watermark save if current function has mode 1 or 2
t23_emit_fn_prologue:
    call t23_in_active_region
    test eax, eax
    jz .done
    mov byte [t23_used], 1
    mov rdi, RT_INT_REGION_MARK
    call emit_call_runtime
    mov rdi, [t23_mark_disp]
    call emit_mov_rbp_disp32_from_rax
.done:
    ret

; Emits Tier-2 region frame rewind (mode 1) or return promotion (mode 2) before leave;ret
t23_emit_fn_return:
    call t23_in_active_region
    test eax, eax
    jz .done
    mov byte [t23_used], 1
    cmp eax, 2
    je .promote
    ; Mode 1 (scalar return in rax / xmm0): preserve rax across restore
    call emit_push_rax
    mov rdi, [t23_mark_disp]
    call emit_mov_rcx_from_rbp_disp32
    mov rdi, RT_INT_REGION_RESTORE
    call emit_call_runtime
    call emit_pop_rax
    ret
.promote:
    ; Mode 2 (pointer return in rax): promote(rcx = saved_mark, rdx = rax) -> rax
    call emit_mov_rdx_rax
    mov rdi, [t23_mark_disp]
    call emit_mov_rcx_from_rbp_disp32
    mov rdi, RT_INT_REGION_PROMOTE
    call emit_call_runtime
.done:
    ret

; Emits Tier-2 region alloc (when in active region fn) else Tier-3 slab alloc
t23_emit_scoped_alloc:
    mov byte [t23_used], 1
    call t23_in_active_region
    test eax, eax
    jz .slab
    mov rdi, RT_INT_REGION_ALLOC
    jmp emit_call_runtime
.slab:
    mov rdi, RT_INT_SLAB_ALLOC
    jmp emit_call_runtime

; Emits Tier-3 slab alloc directly (for vec headers, vec buffers, closures, smaps)
t23_emit_slab_alloc:
    mov byte [t23_used], 1
    mov rdi, RT_INT_SLAB_ALLOC
    jmp emit_call_runtime

; Emits Tier-2 or Tier-3 string concatenation (rcx = left, rdx = right -> rax)
t23_emit_strcat:
    mov byte [t23_used], 1
    call t23_in_active_region
    test eax, eax
    jz .slab
    mov rdi, RT_INT_STRCAT_T2
    jmp emit_call_runtime
.slab:
    mov rdi, RT_INT_STRCAT_T3
    jmp emit_call_runtime

; Array / tuple / struct literal allocator (rbx = AST expr ptr, rcx = size at runtime)
; Preserves 57_heap_limit.void at top-level for raw EXPR_ARRAY, uses Tier-2/3 everywhere else!
t23_emit_array_alloc:
    cmp qword [current_codegen_function], -1
    jne t23_emit_scoped_alloc
    cmp qword [rbx], EXPR_ARRAY
    jne t23_emit_slab_alloc
    mov rdi, RT_ALLOC
    jmp emit_call_runtime

; Emits EXPR_FREE (rbx = AST expr ptr, [rbx+8] = target expr index) -> rax = 0
t23_emit_free_expr:
    mov byte [t23_used], 1
    mov rdi, [rbx + 8]
    push rdi
    call emit_expr
    call emit_mov_rcx_rax
    pop rdi
    call expr_type_full
    cmp rax, TYPE_VEC
    je .vec
    mov rdi, RT_INT_SLAB_FREE
    jmp emit_call_runtime
.vec:
    mov rdi, RT_INT_VEC_FREE
    jmp emit_call_runtime

; Finalizes virtual zero-tail arena base pointers right after write_import_block
t23_finalize_arenas:
    cmp byte [t23_used], 0
    je .done
    ; Compute aligned start offset of virtual zero-tail right after import block
    lea rax, [code_buffer]
    mov rcx, [code_buffer_ptr]
    sub rcx, rax                        ; total emitted file payload bytes
    mov rdx, rcx
    add rdx, 15
    and rdx, -16                        ; aligned tail start offset from code start
    mov r8, rdx
    sub r8, rcx
    add r8, T23_REGION_SIZE + T23_SLAB_SIZE + 64
    mov [generated_zero_tail], r8

    ; Write region_base and slab_base virtual addresses into t23_ctl block inside code_buffer
    mov r9, [image_base]
    add r9, 0x1000
    add r9, rdx                         ; r9 = VA of Tier-2 Region Arena
    lea rdi, [code_buffer]
    add rdi, [code_end_offset]
    add rdi, [t23_ctl_off]
    mov [rdi + 8], r9                   ; ctl.region_base
    add r9, T23_REGION_SIZE
    mov [rdi + 24], r9                  ; ctl.slab_base
.done:
    ret

; Emits the NASM-assembled Tier-2 + Tier-3 runtime routines before RT_WRITE (offsets[0])
t23_emit_runtime_helpers:
    cmp byte [t23_used], 0
    je .done
    call get_current_offset
    mov [t23_tpl_base], rax

    cmp byte [win_threads],0
    jne .skip_dp
    ; Record data patch for movabs r9, <t23_ctl_va> immediate at tpl_base + 2
    mov rcx, [data_patch_count]
    cmp rcx, 4096
    jae .skip_dp
    lea rdx, [rax + 2]
    mov [data_patch_pos + rcx*8], rdx
    mov rdx, [t23_ctl_off]
    mov [data_patch_off + rcx*8], rdx
    inc qword [data_patch_count]
.skip_dp:

    ; Populate runtime_offsets[16..24]
    mov r8, rax
    lea rcx, [r8 + (t23_tpl_slab_alloc - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_SLAB_ALLOC*8], rcx
    lea rcx, [r8 + (t23_tpl_slab_free - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_SLAB_FREE*8], rcx
    lea rcx, [r8 + (t23_tpl_vec_free - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_VEC_FREE*8], rcx
    lea rcx, [r8 + (t23_tpl_region_alloc - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_REGION_ALLOC*8], rcx
    lea rcx, [r8 + (t23_tpl_region_mark - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_REGION_MARK*8], rcx
    lea rcx, [r8 + (t23_tpl_region_restore - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_REGION_RESTORE*8], rcx
    lea rcx, [r8 + (t23_tpl_region_promote - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_REGION_PROMOTE*8], rcx
    lea rcx, [r8 + (t23_tpl_strcat_t2 - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_STRCAT_T2*8], rcx
    lea rcx, [r8 + (t23_tpl_strcat_t3 - t23_tpl_start)]
    mov [runtime_offsets + RT_INT_STRCAT_T3*8], rcx

    ; Record call_site patch for OOM jmp rel32 -> RT_EXIT
    mov rcx, [call_site_count]
    cmp rcx, 4096
    jae .skip_cs
    lea rdx, [r8 + (t23_tpl_oom_disp - t23_tpl_start)]
    mov [call_site_pos + rcx*8], rdx
    mov qword [call_site_func + rcx*8], RT_MARKER + RT_EXIT
    inc qword [call_site_count]
.skip_cs:

    ; Workers own a region and slab. Swap the control-block accessor
    ; without changing any intra-template relative call displacements.
    cmp byte [win_threads],0
    je .single_thread
    lea rdi,[t23_worker_ctl]
    mov esi,t23_worker_end-t23_worker_ctl
    call write_template
    lea rdi,[t23_tpl_region_mark]
    mov esi,t23_tpl_end-t23_tpl_region_mark
    call write_template
    ret
.single_thread:
    ; Copy the entire position-independent machine-code template
    lea rdi, [t23_tpl_start]
    mov rsi, t23_tpl_end - t23_tpl_start
    call write_template
.done:
    ret

; ---------------------------------------------------------------------------
; Position-independent target machine-code template (copied into output image)
; Never touches r10, r11, or xmm0..xmm15.
; ---------------------------------------------------------------------------
t23_worker_ctl:
    mov r9,r15
    ret
    times 7 nop
t23_worker_end:
t23_tpl_start:
t23_tpl_get_ctl:
    db 0x49, 0xB9                       ; movabs r9, <t23_ctl_va> (patched at +2)
    dq 0
    ret

t23_tpl_region_mark:
    call t23_tpl_get_ctl
    mov rax, [r9 + 0]
    ret

t23_tpl_region_restore:
    call t23_tpl_get_ctl
    mov [r9 + 0], rcx
    ret

t23_tpl_slab_alloc:
    cmp rcx, 1
    jae .nz
    mov ecx, 1
.nz:
    xor edx, edx
    mov r8d, 16
.bin_lp:
    cmp r8, rcx
    jae .bin_ok
    shl r8, 1
    inc edx
    cmp edx, 16
    jb .bin_lp
    jmp t23_tpl_oom
.bin_ok:
    call t23_tpl_get_ctl
    mov rax, [r9 + 32 + rdx*8]
    test rax, rax
    jz .bump
    mov rcx, [rax]
    mov [r9 + 32 + rdx*8], rcx
    mov qword [rax - 16], 0x534C4142
    ret
.bump:
    lea rcx, [r8 + 16]
    mov rax, [r9 + 16]
    add rcx, rax
    cmp rcx, T23_SLAB_SIZE
    ja t23_tpl_oom
    mov [r9 + 16], rcx
    add rax, [r9 + 24]
    mov qword [rax], 0x534C4142
    mov [rax + 8], rdx
    add rax, 16
    ret

t23_tpl_slab_free:
    call t23_tpl_get_ctl
    mov rax, [r9 + 24]
    lea rdx, [rax + 16]
    cmp rcx, rdx
    jb .noop
    add rax, T23_SLAB_SIZE
    cmp rcx, rax
    jae .noop
    cmp qword [rcx - 16], 0x534C4142
    jne .noop
    mov rdx, [rcx - 8]
    cmp rdx, 16
    jae .noop
    mov qword [rcx - 16], 0x46524545
    mov rax, [r9 + 32 + rdx*8]
    mov [rcx], rax
    mov [r9 + 32 + rdx*8], rcx
.noop:
    xor eax, eax
    ret

t23_tpl_vec_free:
    test rcx, rcx
    jz .done
    call t23_tpl_get_ctl
    mov rax, [r9 + 24]
    lea rdx, [rax + 16]
    cmp rcx, rdx
    jb .done
    add rax, T23_SLAB_SIZE
    cmp rcx, rax
    jae .done
    cmp qword [rcx - 16], 0x534C4142
    jne .done
    push rcx
    mov rcx, [rcx + 16]
    call t23_tpl_slab_free
    pop rcx
    call t23_tpl_slab_free
.done:
    xor eax, eax
    ret

t23_tpl_region_alloc:
    cmp rcx, 1
    jae .nz
    mov ecx, 1
.nz:
    add rcx, 15
    and rcx, -16
    call t23_tpl_get_ctl
    mov rax, [r9 + 0]
    lea rdx, [rax + rcx + 16]
    cmp rdx, T23_REGION_SIZE
    ja t23_tpl_slab_alloc
    mov [r9 + 0], rdx
    add rax, [r9 + 8]
    mov qword [rax], 0x52474E32
    mov [rax + 8], rcx
    add rax, 16
    ret

t23_tpl_region_promote:
    push rsi
    push rdi
    push rbx
    mov rbx, rcx                        ; saved_mark
    call t23_tpl_get_ctl
    mov rax, [r9 + 8]                   ; region_base
    lea r8, [rax + rbx + 16]
    cmp rdx, r8
    jb .no_copy
    mov rcx, [r9 + 0]
    add rcx, rax
    cmp rdx, rcx
    jae .no_copy
    mov r8, [rdx - 8]                   ; aligned payload size
    test rbx, rbx
    jz .to_slab
    ; Slide-compact down to caller's Tier-2 region frame at saved_mark
    lea rdi, [rax + rbx + 16]
    cmp rdi, rdx
    je .at_base
    mov rsi, rdx
    mov rcx, r8
    mov rax, rdi
    cld
    rep movsb
    mov rdi, rax
.at_base:
    mov qword [rdi - 16], 0x52474E32
    mov [rdi - 8], r8
    lea rcx, [rbx + r8 + 16]
    mov [r9 + 0], rcx
    mov rax, rdi
    pop rbx
    pop rdi
    pop rsi
    ret
.to_slab:
    push rdx
    push r8
    mov rcx, r8
    call t23_tpl_slab_alloc
    pop rcx
    pop rsi
    mov rdi, rax
    push rax
    cld
    rep movsb
    call t23_tpl_get_ctl
    mov qword [r9 + 0], 0
    pop rax
    pop rbx
    pop rdi
    pop rsi
    ret
.no_copy:
    mov [r9 + 0], rbx
    mov rax, rdx
    pop rbx
    pop rdi
    pop rsi
    ret

t23_tpl_strcat_t2:
    push rbx
    push r12
    push r13
    push rsi
    push rdi
    mov rbx, rcx
    mov r12, rdx
    xor r13d, r13d
.la:
    cmp byte [rbx + r13], 0
    je .la_dn
    inc r13
    jmp .la
.la_dn:
    xor edx, edx
.lb:
    cmp byte [r12 + rdx], 0
    je .lb_dn
    inc rdx
    jmp .lb
.lb_dn:
    push rdx
    lea rcx, [r13 + rdx + 1]
    call t23_tpl_region_alloc
    pop rdx
    mov rdi, rax
    mov rsi, rbx
    mov rcx, r13
    cld
    rep movsb
    mov rsi, r12
    mov rcx, rdx
    rep movsb
    mov byte [rdi], 0
    pop rdi
    pop rsi
    pop r13
    pop r12
    pop rbx
    ret

t23_tpl_strcat_t3:
    push rbx
    push r12
    push r13
    push rsi
    push rdi
    mov rbx, rcx
    mov r12, rdx
    xor r13d, r13d
.la:
    cmp byte [rbx + r13], 0
    je .la_dn
    inc r13
    jmp .la
.la_dn:
    xor edx, edx
.lb:
    cmp byte [r12 + rdx], 0
    je .lb_dn
    inc rdx
    jmp .lb
.lb_dn:
    push rdx
    lea rcx, [r13 + rdx + 1]
    call t23_tpl_slab_alloc
    pop rdx
    mov rdi, rax
    mov rsi, rbx
    mov rcx, r13
    cld
    rep movsb
    mov rsi, r12
    mov rcx, rdx
    rep movsb
    mov byte [rdi], 0
    pop rdi
    pop rsi
    pop r13
    pop r12
    pop rbx
    ret

t23_tpl_oom:
    mov ecx, 1
    db 0xE9                             ; jmp rel32 -> RT_EXIT
t23_tpl_oom_disp:
    dd 0
t23_tpl_end:
