; Per-invocation memoization for recursion and repeated pure loop calls.
; A failed purity check always leaves the ordinary call path in place.
section .bss
memo_entry_offset resq 1
memo_pure resb 512
memo_expensive resb 512
memo_loop_level resd 1
memo_cache_target resq 1
memo_direct resb 1
memo_calls resd 1
memo_budget resd 1
section .text

; rbx = function index, r13 = statement chain. Keep the public entry at the
; root wrapper. Only verified self-calls share its private stack storage.
emit_memo_entry:
    mov qword [memo_entry_offset],-1
    mov qword [memo_cache_target],-1
    mov dword [memo_loop_level],0
    mov byte [memo_direct],1
    mov byte [memo_pure+rbx],0
    mov byte [memo_expensive+rbx],0
    mov dword [memo_calls],0
    mov dword [memo_budget],512
    mov rdi,r13
    call memo_check_chain
    test eax,eax
    jz .done
    mov rax,[current_param_counts_ptr]
    cmp qword [rax+rbx*8],4
    ja .done
    mov byte [memo_pure+rbx],1
    cmp qword [rax+rbx*8],1
    jne .done
%ifndef VOID_DISABLE_PREFIX
    call prefix_analyze
%ifndef VOID_DISABLE_AFFINE
    call try_affine
    test eax,eax
    jnz .lowered
%endif
%endif
    cmp dword [memo_calls],0
    je .cost
    mov byte [memo_expensive+rbx],1
.cost:
    cmp dword [memo_calls],2
    jb .done
    cmp byte [memo_direct],0
    je .cache
    call try_recurrence
    test eax,eax
    jnz .lowered
.cache:
    call get_current_offset
    add rax,memo_lookup-memo_root
    mov [memo_entry_offset],rax
    lea rdi,[memo_root]
    mov esi,memo_body-memo_root
    call write_template
.done:
    xor eax,eax
.lowered:
    ret

; Effects are checked in declaration order. Only values owned by this
; invocation and earlier verified integer functions can contribute to a
; pure result. A local mutation disqualifies the algebraic rewrite only.
memo_check_chain:
    push r12
.next:
    cmp rdi,-1
    je .yes
    dec dword [memo_budget]
    js .no
    call get_stmt_ptr_codegen
    mov r12,rax
    cmp qword [r12],STMT_RETURN
    je .expression
    cmp qword [r12],STMT_ASSIGN
    je .assign
    cmp qword [r12],STMT_FOR
    je .for
    cmp qword [r12],STMT_WHILE
    je .while
    cmp qword [r12],STMT_IF
    jne .no
    mov rdi,[r12+16]
    call memo_check_chain
    test eax,eax
    jz .no
    mov rdi,[r12+24]
    call memo_check_chain
    test eax,eax
    jz .no
    jmp .expression
.assign:
    mov byte [memo_direct],0
    mov rdx,[r12+8]
    call memo_owned_integer
    test eax,eax
    jz .no
    mov rdi,[r12+16]
    jmp .check
.for:
    mov rdx,[r12+8]
    call memo_owned_integer
    test eax,eax
    jz .no
    mov rax,[r12+24]
    shl rax,4
    add rax,[current_loop_info_ptr]
    push qword [rax+8]
    mov rdi,[rax]
    call memo_check_expr
    pop rdi
    test eax,eax
    jz .no
    jmp .condition
.while:
    mov rdi,[r12+8]
.condition:
    call memo_check_expr
    test eax,eax
    jz .no
    mov byte [memo_direct],0
    mov byte [memo_expensive+rbx],1
    inc dword [memo_loop_level]
    mov rdi,[r12+16]
    call memo_check_chain
    dec dword [memo_loop_level]
    jmp .checked
.expression:
    mov rdi,[r12+8]
.check:
    call memo_check_expr
.checked:
    test eax,eax
    jz .no
    mov rdi,[r12+32]
    jmp .next
.no:
    xor eax,eax
    pop r12
    ret
.yes:
    mov eax,1
    pop r12
    ret

memo_check_expr:
    dec dword [memo_budget]
    js .no
    cmp rdi,[expr_count]
    jae .no
    mov rax,[current_expr_type_ptr]
    cmp qword [rax+rdi*8],1
    ja .no
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    je .yes
    cmp qword [rax],EXPR_VARIABLE
    je .variable
    cmp qword [rax],EXPR_CALL
    je .call
    cmp qword [rax],EXPR_BINARY
    jne .no
    mov rdi,[rax+16]
    push qword [rax+24]
    call memo_check_expr
    pop rdi
    test eax,eax
    jz .no
    jmp memo_check_expr
.variable:
    mov rdx,[rax+8]
    jmp memo_owned_integer
.yes:
    mov eax,1
    ret
.call:
    cmp qword [rax+24],4
    ja .no
    mov rcx,[rax+8]
    cmp rcx,rbx
    je .self
    ja .no
    cmp byte [memo_pure+rcx],1
    jne .no
    mov byte [memo_direct],0
    cmp byte [memo_expensive+rcx],1
    jne .argument
    mov byte [memo_expensive+rbx],1
    cmp qword [rax+24],0
    je .argument
    cmp dword [memo_loop_level],0
    je .argument
%ifndef VOID_DISABLE_LOOP_CACHE
    mov [memo_cache_target],rcx
%endif
    jmp .argument
.self:
    inc dword [memo_calls]
.argument:
    mov rdx,[rax+16]
    mov rcx,[rax+24]
.args:
    test rcx,rcx
    jz .yes
    mov rax,[current_call_args_ptr]
    mov rdi,[rax+rdx*8]
    push rcx
    push rdx
    call memo_check_expr
    pop rdx
    pop rcx
    test eax,eax
    jz .no
    inc rdx
    dec rcx
    jmp .args
.no:
    xor eax,eax
    ret

memo_owned_integer:
    xor eax,eax
    cmp rdx,[current_symbol_count]
    jae .done
    mov rcx,[current_symbol_owner_ptr]
    lea rdi,[rbx+1]
    cmp [rcx+rdx*8],rdi
    jne .done
    mov rcx,[current_symbol_type_ptr]
    cmp qword [rcx+rdx*8],1
    setbe al
.done:
    ret

; Position-independent template. r15 is callee-saved on both ABIs and
; reserved across the pure body. The bitmap is the only initialized state.
; Hash collisions evict completed results. Never publish a pending call.
memo_root:
    push r15
    sub rsp,1040
    mov r15,rsp
    mov qword [r15],0
    call memo_lookup
    add rsp,1040
    pop r15
    ret
memo_lookup:
    mov edx,ecx
    and edx,63
    bt [r15],rdx
    jnc .miss
    cmp [r15+rdx*8+8],rcx
    jne .miss
    mov rax,[r15+rdx*8+520]
    ret
.miss:
    push rcx
    call memo_body
    pop rcx
    mov edx,ecx
    and edx,63
    mov [r15+rdx*8+8],rcx
    mov [r15+rdx*8+520],rax
    bts [r15],rdx
    ret
memo_body:

; A single last-result slot per caller. The full argument is evaluated
; normally, including its side effects. The callee cannot see this frame.
emit_loop_call:
    cmp qword [loop_depth],0
    je emit_call_function_patch
    cmp rdi,[memo_cache_target]
    jne emit_call_function_patch
    push rbx
    push r12
    mov rbx,rdi
    mov r12,[frame_size_bytes]
    neg r12
    sub r12,16
    call emit_cache_address
    cmp byte [aff_fast+rbx],0
    je .prefix
    ; All nonpositive bounds have the same zero-step result. Normalize
    ; before probing the last-result cache, after argument evaluation.
    lea rdi,[cache_bound]
    mov esi,cache_bound_end-cache_bound
    call write_template
    jmp .cache_only
.prefix:
    cmp qword [prefix_root+rbx*8],0
    jne emit_prefix_call
.cache_only:
    ; Select the suffix comparing exactly the supplied registers.
    mov rax,[current_param_counts_ptr]
    mov rax,[rax+rbx*8]
    lea rdi,[cache_valid]
    imul rax,cache_compare_size
    sub rdi,rax
    lea rsi,[cache_call]
    sub rsi,rdi
    call write_template
    mov rdi,rbx
    call emit_call_function_patch
    call emit_cache_address
    lea rdi,[cache_store]
    mov esi,cache_end-cache_store
    call write_template
    pop r12
    pop rbx
    ret

emit_cache_address:
    lea rdi,[cache_address]
    mov esi,cache_store-cache_address-4
    call write_template
    mov rdi,r12
    jmp write_dword

; Route a miss to the common argument stores. The call and the LEA are
; replaced with their patched equivalents, preserving branch distances.
%macro cache_compare 2
    cmp [r11+%1],%2
    jne short cache_miss
%endmacro
cache_compare_start:
    cache_compare 32,r9
cache_compare_size equ $-cache_compare_start
    cache_compare 24,r8
    cache_compare 16,rdx
    cache_compare 8,rcx
cache_valid:
%if cache_valid-cache_compare_start != 4*cache_compare_size
    %error Cache probe instruction sizes differ
%endif
    cmp byte [r11],0
    je cache_miss
    mov rax,[r11+40]
    jmp cache_end
cache_miss:
    mov [r11+8],rcx
    mov [r11+16],rdx
    mov [r11+24],r8
    mov [r11+32],r9
cache_call:
    call $+5
cache_address:
    lea r11,[rbp+0x12345678]
cache_store:
    mov [r11+40],rax
    mov byte [r11],1
cache_end:

cache_bound:
    xor edx,edx
    test rcx,rcx
    cmovs rcx,rdx
cache_bound_end:
