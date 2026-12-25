; Native state front end. Compile directly from the regular Void lexer to x64.
; The compiler cursor (rdi) is restored by the shared lexer wrapper.
%include "compiler/state/native_layout.inc"
section .data
ns_kw_state db 'state',0
ns_kw_int db 'int',0
ns_kw_plan db 'plan',0
ns_kw_flat db 'flat',0
ns_kw_blocks db 'blocks',0
ns_kw_query db 'query',0
ns_kw_min db 'min',0
ns_kw_max db 'max',0
ns_kw_by db 'by',0
ns_kw_tie db 'tie',0
ns_kw_seed db 'seed',0
ns_kw_input db 'input',0
ns_kw_rand db 'rand',0
ns_kw_put db 'put',0
ns_kw_del db 'delete',0
ns_kw_each db 'each',0
ns_kw_batch db 'batch',0
ns_kw_dump db 'dump',0
section .bss
global ns_has_input, ns_has_long, ns_names, ns_blob, ns_length, ns_meta, ns_marker, ns_body, ns_group_bytes
ns_group_bytes resq 1
ns_marker resq 1
ns_saved_sp resq 1
ns_meta resd NS_RATES/4+NS_FIELDS
ns_deletes resd 1
ns_written resd 1
ns_has_input resb 1
ns_main_body resb 1
ns_has_draw resb 1
ns_has_long resb 1
alignb 4
ns_write_slot resd 1 ; -1 none, NS_SLOTS dynamic or multiple, else one literal
ns_root_count resq 1
ns_sources resd 1
ns_rejected resd 1
ns_nbulk resd 1
ns_ndrift resd 1
ns_reads resd 1
ns_dump_site resq 1
ns_drift_begin resq 1
ns_drift_print resq 1
ns_drift_end resq 1
ns_bulk_site resd 1024
ns_bulk_field resd 1024
ns_names resb (1+NS_FIELDS+NS_QUERIES+NS_VARS)*64
ns_nvar resq 1
ns_nesting resq 1
ns_expr_depth resd 1
ns_saved_index resd 1
ns_last_store resq 1
ns_last_var resd 1
ns_var_used resb NS_VARS
ns_r9_barriers resq 1
; Abstract expression state for the batch lowering. Only these forms have
; one RNG effect, no mutation and a statically bounded lookup.
%define NS_DRAW 1
%define NS_MASKED 2
%define NS_LOOKUP 3
%define NS_LITERAL 4
%define NS_COUNTER 5
%define NS_COUNTER_MASK 6
%define NS_SCALED 7
%define NS_CYCLIC 8
%define NS_ZERO_QUERY 9
%define NS_LINEAR 10
%define NS_INPUT 11
ns_addend resd 1
ns_factor resd 1
ns_form resd 1
ns_mask resd 1
ns_lookup_query resd 1
ns_upper resd 1                  ; inclusive upper bound for the last expression
ns_field_upper resd NS_FIELDS    ; join of every possible write in the program
ns_length resq 1
ns_body resq 1
ns_blob resb 65536
section .text
%include "compiler/state/native_runtime.inc"

%define ns_store ns_names
%define ns_fields (ns_names+64)
%define ns_queries (ns_fields+64*NS_FIELDS)
%define ns_vars (ns_queries+64*NS_QUERIES)

; Emit a fixed instruction sequence; compiler-time rdi is always the output cursor.
%macro nsraw 1-*
    jmp short %%emit
%%bytes: db %1
%rep %0-1
    %rotate 1
    db %1
%endrep
%%emit:
    push rsi
    push rcx
    lea rsi,[rel %%bytes]
    mov ecx,%%emit-%%bytes
    rep movsb
    pop rcx
    pop rsi
    call ns_room
%endmacro
%macro ns_call 1
    ; Only these runtime helpers preserve r9 through all of their paths.
%ifnidni %1, ns_rt_refill
%ifnidni %1, ns_rt_score
%ifnidni %1, ns_rt_store_payload
    inc qword [ns_r9_barriers]
%endif
%endif
%endif
    mov eax,%1-ns_rt
    call ns_emit_call
%endmacro
%macro ns_need 1
    cmp byte [current_token],%1
    jne ns_abort
    call ns_next
%endmacro
%macro ns_word 2
    lea rsi,[rel %1]
    call ns_word_is
    test eax,eax
    jnz %2
%endmacro
ns_room:
    lea rax,[ns_blob+65536-128]
    cmp rdi,rax
    ja ns_abort
    ret
ns_emit_call:
    inc dword [ni_calls]
    push rax
    mov al,0xe8
    stosb
    pop rax
    lea rdx,[ns_blob]
    add rax,rdx
    sub rax,rdi
    sub eax,4
    stosd
    jmp ns_room
ns_word_is:
    cmp byte [current_token],TOKEN_IDENT
    jne .no
    push rdi
    lea rdi,[token_text]
    call str_eq_literal
    pop rdi
    ret
.no: xor eax,eax
    ret
ns_next:
    push rdi
    call next_token
    pop rdi
    cmp qword [parse_error_flag],0
    jne ns_abort
    ret
ns_name:                         ; copy current identifier into rsi
    cmp byte [current_token],TOKEN_IDENT
    jne ns_abort
    push rdi
    lea rdi,[token_text]
    call strlen
    cmp eax,63
    ja ns_abort
    mov rcx,rax
    inc rcx
    mov rdi,rsi
    lea rsi,[token_text]
    rep movsb
    pop rdi
    jmp ns_next
ns_lookup:                       ; rdx table, ecx count -> eax index or -1
    push rdi
    xor r8d,r8d
.loop:
    cmp r8d,ecx
    jae .missing
    lea rdi,[token_text]
    mov rsi,rdx
    call str_eq_literal
    test eax,eax
    jnz .found
    add rdx,64
    inc r8d
    jmp .loop
.found:
    mov eax,r8d
    pop rdi
    ret
.missing:
    mov eax,-1
    pop rdi
    ret
ns_field:
    cmp byte [current_token],TOKEN_IDENT
    jne ns_abort
    lea rdx,[ns_fields]
    mov ecx,[ns_meta]
    call ns_lookup
    test eax,eax
    js ns_abort
    push rax
    call ns_next
    pop rax
    ret
ns_var:
    lea rdx,[ns_vars]
    mov ecx,[ns_nvar]
    call ns_lookup
    test eax,eax
    js .done
    mov byte [ns_var_used+rax],1
.done:
    ret
ns_newvar:
    call ns_var
    test eax,eax
    jns ns_abort
    mov rax,[ns_nvar]
    cmp eax,NS_VARS
    jae ns_abort
    inc qword [ns_nvar]
    push rax
    shl eax,6
    lea rsi,[ns_vars]
    add rsi,rax
    call ns_name
    pop rax
    ret
ns_literal:
    cmp byte [current_token],TOKEN_NUMBER
    jne ns_abort
    cmp qword [token_is_float],0
    jne ns_abort
    mov rax,[token_number]
    mov edx,eax
    cmp rdx,rax
    jne ns_abort
    push rax
    call ns_next
    pop rax
    ret
ns_store_name:
    lea rsi,[ns_store]
    call ns_word_is
    test eax,eax
    jz ns_abort
    jmp ns_next
ns_parse:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    mov [ns_saved_sp],rsp
    mov qword [parse_error_flag],0
    mov byte [nf_active],0
    mov qword [nf_begin],0
    mov qword [nf_exit],0
    mov qword [nf_end],0
    mov byte [nf_counter],0
    mov byte [ns_has_draw],0
    mov byte [ns_has_input],0
    mov byte [ns_main_body],0
    mov byte [stream_pair],0
    mov byte [ns_has_long],0
    mov byte [ni_fused],0
    mov dword [ni_bulk],0
    mov dword [ni_puts],0
    mov qword [ni_start],0
    mov qword [ni_begin],0
    mov qword [ni_end],0
    mov dword [ni_var],-1
    mov qword [ns_group_bytes],0
    mov qword [ns_nvar],0
    mov dword [ns_written],0
    mov dword [ns_write_slot],-1
    mov dword [ns_sources],0
    mov dword [ns_rejected],0
    mov dword [ns_nbulk],0
    mov dword [ns_ndrift],0
    mov dword [ns_reads],0
    mov qword [ns_dump_site],0
    mov qword [ns_drift_print],0
    mov qword [ns_drift_end],0
    mov qword [ns_nesting],0
    mov dword [ns_expr_depth],0
    mov dword [ns_saved_index],0
    mov qword [ns_last_store],0
    mov qword [scatter_let],0
    mov qword [scatter_end],0
    mov qword [ns_r9_barriers],0
    lea rdi,[ns_meta]
    mov dword [ns_deletes],0
    mov ecx,NS_RATES/4
    xor eax,eax
    rep stosd
    mov eax,-1
    mov ecx,NS_FIELDS
    rep stosd
    lea rdi,[ns_field_upper]
    mov ecx,NS_FIELDS
    xor eax,eax
    rep stosd
    lea rdi,[ns_blob]
    lea rsi,[ns_rt]
    mov ecx,ns_rt_end-ns_rt
    rep movsb
    mov qword [ns_body],ns_rt_end-ns_rt
    call ns_next
    lea rsi,[ns_store]
    call ns_name
    ns_need TOKEN_LPAREN
.fields:
    mov ecx,[ns_meta]
    cmp ecx,NS_FIELDS
    jae ns_abort
    lea rdx,[ns_fields]
    call ns_lookup
    test eax,eax
    jns ns_abort
    mov eax,[ns_meta]
    inc dword [ns_meta]
    shl eax,6
    lea rsi,[ns_fields]
    add rsi,rax
    call ns_name
    cmp byte [current_token],TOKEN_COMMA
    jne .endfields
    call ns_next
    jmp .fields
.endfields:
    ns_need TOKEN_RPAREN
.queries:
    ns_word ns_kw_query,.query
    cmp dword [ns_meta+4],0
    je ns_abort
    cmp dword [ns_meta+4],1
    jne .init_tables
    call ns_bind_key
.init_tables:
    ; Initialize only the answer tables used by this program.
    nsraw 0x49,0x8d,0xbf
    mov eax,NS_BEST
    stosd
    nsraw 0xb9
    mov [ns_root_count],rdi
    mov eax,[ns_meta+4]
    shl eax,12
    stosd
    nsraw 0x48,0xc7,0xc0,0xff,0xff,0xff,0xff,0xf3,0x48,0xab
    ns_call ns_rt_init_plans
    nsraw 0xb8
    mov eax,5489
    stosd
    ns_call ns_rt_seed
    cmp byte [current_token],TOKEN_FN
    jne .state_body
    call ns_next
    ns_need TOKEN_MAIN
    ns_need TOKEN_LPAREN
    ns_need TOKEN_RPAREN
    ns_need TOKEN_MINUS
    ns_need TOKEN_GT
    ns_word ns_kw_int,.main_int
    jmp ns_abort
.main_int:
    call ns_next
    ns_need TOKEN_LBRACE
    mov byte [ns_main_body],1
.state_body:
    call ns_block
    cmp byte [ns_main_body],0
    je .end_body
    cmp byte [current_token],TOKEN_RETURN
    jne .close_main
    call ns_next
    call ns_expr
    nsraw 0x41,0x89,0x87
    mov eax,NS_EXIT_STATUS
    stosd
.close_main:
    ns_need TOKEN_RBRACE
.end_body:
    cmp byte [current_token],TOKEN_EOF
    jne ns_abort
    nsraw 0xc3
    ; NS_PLAN marks eligible single-group queries. The second mask pins
    ; explicit plans. Unpinned candidates start flat and adapt at runtime.
    xor ecx,ecx
.choose:
    bt [ns_meta+NS_PLAN+4],ecx
    jc .next_plan
    imul edx,ecx,20
    lea rsi,[ns_meta+8]
    add rsi,rdx
    cmp dword [rsi+16],1
    jne .next_plan
    cmp dword [ns_deletes],0
    jne .use_blocks
    mov eax,[rsi+4]
    bt [ns_written],eax
    jnc .next_plan
.use_blocks:
    bts [ns_meta+NS_PLAN],ecx
.next_plan:
    inc ecx
    cmp ecx,[ns_meta+4]
    jb .choose
    cmp dword [ns_meta+NS_PLAN],0
    jne .has_blocks
    ; Only auto single-query programs may install lazy group membership.
    cmp dword [ns_meta+4],1
    jne .flat_only
    cmp dword [ns_meta+NS_PLAN+4],0
    jne .flat_only
    mov eax,[ns_meta+24]
    cmp eax,2
    jb .flat_only
    cmp eax,GM_GROUPS
    ja .flat_only
    mov dword [ns_blob+ns_remove_hook-ns_rt+1],ns_group_remove-ns_remove_hook-5
    mov dword [ns_blob+ns_add_hook-ns_rt+1],ns_group_add-ns_add_hook-5
    mov byte [ns_blob+ns_group_enabled-ns_rt],1
    shl eax,GM_SHIFT
    add eax,GM_BITS-GM_BASE
    mov [ns_group_bytes],rax
    jmp .has_blocks
.flat_only:
    ; Remove summary maintenance entirely for flat-only programs.
    mov dword [ns_blob+ns_remove_hook-ns_rt],0x00441f0f
    mov byte [ns_blob+ns_remove_hook-ns_rt+4],0
    mov dword [ns_blob+ns_add_hook-ns_rt],0x00441f0f
    mov byte [ns_blob+ns_add_hook-ns_rt+4],0
.has_blocks:
    ; A bulk update is deferred only if its rate never changes and nothing
    ; observes its destination except terminal dump. Record replacement rebases it.
    xor ecx,ecx
.prove:
    mov edx,[ns_meta+NS_RATES+rcx*4]
    cmp edx,NS_FIELDS
    jae .reject
    bt [ns_written],edx
    jc .reject
    cmp dword [ns_meta+NS_RATES+rdx*4],-1
    jne .reject
    bt [ns_sources],ecx
    jc .reject
    bt [ns_written],ecx
    jc .reject
    jmp .next_proof
.reject:
    ; Keep the original dependence graph intact until every proof is checked.
    bts [ns_rejected],ecx
.next_proof:
    inc ecx
    cmp ecx,NS_FIELDS
    jb .prove
    xor ecx,ecx
.clear:
    bt [ns_rejected],ecx
    jnc .keep
    mov dword [ns_meta+NS_RATES+rcx*4],-1
.keep:
    inc ecx
    cmp ecx,NS_FIELDS
    jb .clear
    xor ecx,ecx
.patch:
    cmp ecx,[ns_nbulk]
    jae .patched
    mov edx,[ns_bulk_field+rcx*4]
    cmp dword [ns_meta+NS_RATES+rdx*4],-1
    je .skip_patch
    mov edx,[ns_bulk_site+rcx*4]
    mov eax,ns_rt_step-ns_rt
    sub eax,edx
    sub eax,4
    lea rsi,[ns_blob]
    mov [rsi+rdx],eax
.skip_patch:
    inc ecx
    jmp .patch
.patched:
    ; The RNG state is private. Preserve evaluation of seed expressions,
    ; but skip filling 624 words if no statement can consume them.
    cmp byte [ns_has_draw],0
    jne .retain_rng
    mov byte [ns_blob+ns_rt_seed-ns_rt],0xc3
.retain_rng:
%ifndef VOID_DISABLE_STREAM_FOLD
    call nf_commit
%endif
    call ns_plan_drift
    cmp qword [ns_dump_site],0
    je .finish
    ; Emit contiguous row output with fixed per-field displacements. Metadata
    ; has been validated, so the terminal loop requires no field dispatch.
    mov rdx,[ns_dump_site]
    mov rax,rdi
    sub rax,rdx
    sub eax,4
    mov [rdx],eax
    cmp byte [ns_blob+ns_rt_drift.cache_flag-ns_rt],2
    jne .dump_ready
    ns_call ns_drift_flush
.dump_ready:
%ifndef VOID_DISABLE_DUMP_CURSOR
    mov rdx,rdi
    lea rsi,[ni_dump_enter]
    mov ecx,ni_dump_enter_end-ni_dump_enter
    rep movsb
    imul eax,[ns_meta],11
    sub [rdx+ni_dump_enter.limit-ni_dump_enter],eax
%endif
    nsraw 0x31,0xdb
    mov r12,rdi
    nsraw 0x41,0x3b,0x9f
    mov eax,NS_COUNT
    stosd
    nsraw 0x0f,0x83
    mov r13,rdi
    add rdi,4
    xor r14d,r14d
    cmp byte [ns_blob+ns_virtual_tie-ns_rt],2
    je .dense_dump
    nsraw 0x41,0x80,0xbc,0x1f
    mov eax,NS_LIVE
    stosd
    nsraw 0x00,0x0f,0x84
    mov r14,rdi
    add rdi,4
.dense_dump:
    ; The final field may overstore two scratch bytes past its logical end.
    ; Flush before the row so individual fields can append without a guard.
%ifndef VOID_DISABLE_DUMP_CURSOR
    lea rsi,[ni_dump_reserve]
    mov ecx,ni_dump_leave-ni_dump_reserve
    rep movsb
%else
    nsraw 0x81,0xfd
    imul eax,[ns_meta],-11
    add eax,65536-4
    stosd
    nsraw 0x76,0x06,0x49,0x8d,0x45,NS_LINE_FLUSH,0xff,0xd0  ; jbe ready / call flush
    nsraw 0x49,0x8d,0x45,NS_LINE_TABLE,0xff,0xd0    ; load triplet table
    nsraw 0x49,0x8d,0xbc,0x2f                       ; lea rdi,[r15+rbp+buffer]
    mov eax,NS_BYTES+8
    stosd
    nsraw 0x49,0x83,0xc5,NS_LINE_RESERVED           ; select reserved writer
%endif
    xor ebp,ebp
.dump_field:
    cmp byte [ns_blob+ns_rt_drift.cache_flag-ns_rt],3
    jne .pair_ok
    ; Every live row is in group zero. The initializer and each
    ; assignment were checked, so emit the literal directly.
    cmp ebp,[ns_meta+8]
    jne .virtual_value
    nsraw 0x66,0xc7,0x07,0x30,0x0a,0x48,0x83,0xc7,0x02
    jmp .next_line
.virtual_value:
    call ns_virtual_dump
    jc .emit_line
    jmp .physical
.pair_ok:
%ifndef VOID_DISABLE_DUMP_PAIR
    call ns_try_dump_pair
    jc .next_line
%endif
.physical:
    nsraw 0x41,0x8b,0x84,0x9f
    imul eax,ebp,NS_SLOTS*4
    add eax,NS_COL
    stosd
    cmp dword [ns_meta+NS_RATES+rbp*4],-1
    je .emit_line
    nsraw 0x41,0x8b,0x94,0x9f
    imul eax,[ns_meta+NS_RATES+rbp*4],NS_SLOTS*4
    add eax,NS_COL
    stosd
    nsraw 0x41,0x0f,0xaf,0x97
    lea eax,[rbp*4+NS_STEPS]
    stosd
    nsraw 0x01,0xd0
.emit_line:
    mov edx,[ns_field_upper+rbp*4]
    cmp edx,10
    jb .single_digit
    cmp edx,1000
    jb .single_triplet
%ifndef VOID_DISABLE_MEDIUM_DUMP
    ; Leave room for the remaining fields and the specialized put routine.
    lea rax,[ns_blob+65536-4096]
    cmp rdi,rax
    ja .full_line
%ifndef VOID_DISABLE_LONG_DUMP
    cmp edx,NS_LONG_MIN
    jb .medium
    nsraw 0x3d
    mov eax,NS_LONG_MIN
    stosd
    nsraw 0x72,(ni_dump_long_end-ni_dump_long+2)
    mov byte [ns_has_long],1
    lea rsi,[ni_dump_long]
    mov ecx,ni_dump_long_end-ni_dump_long
    rep movsb
    nsraw 0xeb,(ni_dump_medium.done-ni_dump_medium)
.medium:
%endif
    lea rsi,[ni_dump_medium]
    mov ecx,ni_dump_medium.done-ni_dump_medium
    rep movsb
    jmp .next_line
.full_line:
%endif
    nsraw 0x41,0xff,0xd5
    jmp .next_line
.single_digit:
    ; Store digit and newline together.
    nsraw 0x0c,0x30,0xb4,0x0a,0x66,0x89,0x07,0x48,0x83,0xc7,0x02
    jmp .next_line
.single_triplet:
    ; Use the leading triplet directly, without testing its magnitude.
    nsraw 0x41,0x8b,0x14,0xc1,0x89,0x17,0xc1,0xea,0x18
    nsraw 0x48,0x01,0xd7,0xc6,0x07,0x0a,0x48,0xff,0xc7
.next_line:
    inc ebp
    cmp ebp,[ns_meta]
    jb .dump_field
%ifdef VOID_DISABLE_DUMP_CURSOR
    nsraw 0x49,0x83,0xed,NS_LINE_RESERVED,0x48,0x89,0xfd,0x4c,0x29,0xfd,0x81,0xed
    mov eax,NS_BYTES+8
    stosd
%endif
    test r14,r14
    jz .dense_next
    mov rax,rdi
    sub rax,r14
    sub eax,4
    mov [r14],eax
.dense_next:
    nsraw 0xff,0xc3,0xe9
    mov rax,r12
    sub rax,rdi
    sub eax,4
    stosd
    mov rax,rdi
    sub rax,r13
    sub eax,4
    mov [r13],eax
%ifndef VOID_DISABLE_DUMP_CURSOR
    lea rsi,[ni_dump_leave]
    mov ecx,ni_dump_end-ni_dump_leave
    rep movsb
%endif
    nsraw 0xc3
.finish:
    ; The schema fixes both the stack layout and the destination of every
    ; field. Specialize record writes once instead of interpreting descriptors
    ; for every inserted row.
    lea rdx,[ns_blob+ns_rt_put-ns_rt+1]
    mov rax,rdi
    sub rax,rdx
    sub eax,4
    mov [rdx],eax
%ifndef VOID_DISABLE_DRIFT_CACHE
    cmp byte [ns_blob+ns_rt_drift.cache_flag-ns_rt],0
    je .no_cache
    nsraw 0x41,0xc7,0x87
    mov eax,NS_DRIFT
    stosd
    mov eax,-1
    stosd
.no_cache:
%endif
    nsraw 0x8b,0x9c,0x24
    mov eax,[ns_meta]
    lea eax,[rax*8+8]
    stosd
    nsraw 0x81,0xfb
    mov eax,NS_SLOTS
    stosd
    nsraw 0x72,0x03,0x41,0xff,0xe4
    nsraw 0x41,0x80,0xbc,0x1f
    mov eax,NS_LIVE
    stosd
    nsraw 0x00,0x74,0x05
    ns_call ns_rt_remove
    xor ebp,ebp
.store_field:
    nsraw 0x8b,0x84,0x24
    mov eax,[ns_meta]
    sub eax,ebp
    shl eax,3
    stosd
    cmp dword [ns_meta+NS_RATES+rbp*4],-1
    je .store_value
    nsraw 0x8b,0x8c,0x24
    mov eax,[ns_meta]
    sub eax,[ns_meta+NS_RATES+rbp*4]
    shl eax,3
    stosd
    nsraw 0x41,0x0f,0xaf,0x8f
    lea eax,[rbp*4+NS_STEPS]
    stosd
    nsraw 0x29,0xc8
.store_value:
    nsraw 0x41,0x89,0x84,0x9f
    imul eax,ebp,NS_SLOTS*4
    add eax,NS_COL
    stosd
    inc ebp
    cmp ebp,[ns_meta]
    jb .store_field
    ns_call ns_rt_add
    nsraw 0xc3
    lea rax,[ns_blob]
    sub rdi,rax
    mov [ns_length],rdi
    lea rax,[ns_marker]
    jmp ns_return
.query:
    call ns_next
    mov ecx,[ns_meta+4]
    cmp ecx,NS_QUERIES
    jae ns_abort
    lea rdx,[ns_queries]
    call ns_lookup
    test eax,eax
    jns ns_abort
    ns_word ns_kw_rand,ns_abort
    mov eax,[ns_meta+4]
    imul ebx,eax,20
    lea rdx,[ns_meta+8]
    add rbx,rdx
    shl eax,6
    lea rsi,[ns_queries]
    add rsi,rax
    call ns_name
    ns_need TOKEN_ASSIGN
    ns_word ns_kw_min,.order
    ns_word ns_kw_max,.max
    jmp ns_abort
.max: mov dword [rbx+12],-1
.order:
    call ns_next
    ns_need TOKEN_LPAREN
    call ns_field
    mov [rbx+4],eax
    bts [ns_rejected],eax
    ns_need TOKEN_RPAREN
    ns_word ns_kw_by,.by
    jmp ns_abort
.by:
    call ns_next
    call ns_field
    mov [rbx],eax
    bts [ns_rejected],eax
    ns_need TOKEN_LBRACKET
    call ns_literal
    test eax,eax
    jz ns_abort
    cmp eax,4095
    ja ns_abort
    mov [rbx+16],eax
    ns_need TOKEN_RBRACKET
    ns_word ns_kw_tie,.tie
    jmp ns_abort
.tie:
    call ns_next
    call ns_field
    mov [rbx+8],eax
    bts [ns_rejected],eax
    mov ecx,[ns_meta+4]
    inc dword [ns_meta+4]
    ns_word ns_kw_plan,.plan
    jmp .queries
.plan:
    call ns_next
    ns_word ns_kw_flat,.flat
    ns_word ns_kw_blocks,.blocks
    jmp ns_abort
.blocks:
    cmp dword [rbx+16],1
    jne ns_abort
    mov eax,[ns_meta+4]
    dec eax
    bts [ns_meta+NS_PLAN],eax
.flat:
    mov eax,[ns_meta+4]
    dec eax
    bts [ns_meta+NS_PLAN+4],eax
    call ns_next
    jmp .queries
ns_abort:
    mov rsp,[ns_saved_sp]
    call parser_fail
    xor eax,eax
ns_return:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

; Expressions leave their u32 result in eax, with left-to-right evaluation.
ns_expr:
    inc dword [ns_expr_depth]
    cmp dword [ns_expr_depth],128
    ja ns_abort
    call ns_term
.loop:
    mov al,[current_token]
    cmp al,TOKEN_PLUS
    je .op
    cmp al,TOKEN_MINUS
    jne .done
.op:
    push rax
    mov eax,[ns_form]
    push rax
    mov eax,[ns_factor]
    push rax
    mov eax,[ns_upper]
    push rax
    call ns_next
    nsraw 0x50
    call ns_term
    mov esi,[ns_form]
    mov r9d,[ns_upper]
    mov dword [ns_form],0
    mov dword [ns_upper],-1
    pop rdx
    pop r8
    pop rcx
    pop rax
    cmp al,TOKEN_PLUS
    jne .sub
    ; Keep a*i+b as a distinct form. An offset is not an identity
    ; column, even if the multiplier is one.
    cmp ecx,NS_LITERAL
    jne .rhs
    mov ecx,esi
    mov r8d,[ns_factor]
    jmp .linear
.rhs:
    cmp esi,NS_LITERAL
    jne .add
    mov edx,r9d
.linear:
    cmp ecx,NS_SCALED
    je .record
    cmp ecx,NS_COUNTER
    jne .add
    mov r8d,1
.record:
    mov dword [ns_form],NS_LINEAR
    mov [ns_addend],edx
    mov [ns_factor],r8d
.add:
    nsraw 0x59,0x01,0xc8
    jmp .loop
.sub:
    nsraw 0x59,0x29,0xc1,0x89,0xc8
    jmp .loop
.done:
    dec dword [ns_expr_depth]
    ret
ns_term:
    call ns_primary
.loop:
    mov al,[current_token]
    cmp al,TOKEN_MUL
    je .op
    cmp al,TOKEN_PERCENT
    jne .done
.op:
    push rax
    call ns_next
    cmp byte [rsp],TOKEN_PERCENT
    jne .general
    cmp byte [current_token],TOKEN_NUMBER
    jne .general
    call ns_literal
    mov esi,[ns_form]
    mov dword [ns_form],0
    test eax,eax
    jz .zero
    mov ecx,eax
    lea edx,[eax-1]
    mov [ns_upper],edx
    test eax,edx
    jnz .reciprocal
    cmp esi,NS_SCALED
    jne .plain_mask
    mov dword [ns_form],NS_CYCLIC
    jmp .emit_mask
.plain_mask:
    cmp esi,NS_COUNTER
    jne .draw_mask
    mov dword [ns_form],NS_COUNTER_MASK
    jmp .emit_mask
.draw_mask:
    cmp esi,NS_DRAW
    jne .emit_mask
    mov dword [ns_form],NS_MASKED
    mov [ns_mask],edx
.emit_mask:
    push rdx
    nsraw 0x25
    pop rax
    stosd
    jmp .constant_done
.reciprocal:
    ; For K=2^(32+s), certify m*d=K+e with UINT32_MAX*e<K.
    ; Then floor(n*m/K)=floor(n/d) for every u32 n, including multiples.
    ; Try the smallest shift first. A 32-bit multiplier bounds the search.
    mov r9,0x100000000
    xor r10d,r10d
.search_scale:
    lea rax,[r9-1]
    xor edx,edx
    div rcx
    inc rax
    mov r8d,eax
    cmp r8,rax
    jne .wide
    imul rax,rcx
    sub rax,r9
    cmp rax,rcx
    jae .use_div
    mov edx,-1
    imul rax,rdx
    cmp rax,r9
    jb .narrow
    inc r10d
    shl r9,1
    jnc .search_scale
.wide:
    ; For K=2^64, e<d<=UINT32_MAX already implies n*e<K.
    mov rax,-1
    xor edx,edx
    div rcx
    inc rax
    mov r8,rax
    mul rcx
    cmp rdx,1
    jne .use_div
    cmp rax,rcx
    jae .use_div
    push r8
    nsraw 0x89,0xc1,0x48,0xba
    pop rax
    stosq
    nsraw 0x48,0xf7,0xe2
    jmp .remainder
.narrow:
    nsraw 0x89,0xc1,0xba           ; save dividend, load certified multiplier
    mov eax,r8d
    stosd
    nsraw 0xf7,0xe2                 ; edx:eax = n*m
    test r10d,r10d
    jz .remainder
    nsraw 0xc1,0xea
    mov eax,r10d
    stosb
.remainder:
    nsraw 0x69,0xd2
    mov eax,ecx
    stosd
    nsraw 0x29,0xd1,0x89,0xc8
    jmp .constant_done
.use_div:
    nsraw 0xb9
    mov eax,ecx
    stosd
    nsraw 0x31,0xd2,0xf7,0xf1,0x89,0xd0
    jmp .constant_done
.zero:
    nsraw 0x41,0xff,0xe4
.constant_done:
    add rsp,8
    jmp .loop
.general:
    nsraw 0x50
    mov eax,[ns_form]
    push rax
    mov eax,[ns_upper]
    push rax
    call ns_primary
    pop rdx
    pop rcx
    pop rax
    mov esi,[ns_form]
    mov dword [ns_form],0
    mov r8d,[ns_upper]
    mov dword [ns_upper],-1
    cmp al,TOKEN_MUL
    jne .mod
    cmp ecx,NS_COUNTER
    jne .left_literal
    cmp esi,NS_LITERAL
    jne .multiply
    mov edx,r8d
    jmp .scaled
.left_literal:
    cmp ecx,NS_LITERAL
    jne .multiply
    cmp esi,NS_COUNTER
    jne .multiply
.scaled:
    mov [ns_factor],edx
    mov dword [ns_form],NS_SCALED
.multiply:
    nsraw 0x59,0x0f,0xaf,0xc1
    jmp .loop
.mod:
    ; zero divisor uses the generated error exit.
    nsraw 0x85,0xc0,0x75,0x03,0x41,0xff,0xe4
    nsraw 0x89,0xc1,0x58,0x31,0xd2,0xf7,0xf1,0x89,0xd0
    jmp .loop
.done: ret
ns_primary:
    mov dword [ns_form],0
    mov dword [ns_upper],-1
    cmp byte [current_token],TOKEN_NUMBER
    je .number
    cmp byte [current_token],TOKEN_LPAREN
    je .paren
    cmp byte [current_token],TOKEN_IDENT
    jne ns_abort
    ns_word ns_kw_rand,.rand
    lea rdx,[ns_queries]
    mov ecx,[ns_meta+4]
    call ns_lookup
    test eax,eax
    jns .query
    call ns_var
    test eax,eax
    jns .variable
    ns_word ns_kw_input,.input
    jmp ns_abort
.input:
    call ns_next
    ns_need TOKEN_LPAREN
    ns_need TOKEN_RPAREN
    mov byte [ns_has_input],1
    mov dword [ns_form],NS_INPUT
    mov eax,ns_rt_input-ns_rt
    call ns_emit_call             ; preserves the register trip counter
    ret
.variable:
    cmp eax,[ni_var]
    jne .other_var
    mov dword [ns_form],NS_COUNTER
.other_var:
    ; A directly preceding assignment leaves the stored value in eax.
    cmp rdi,[ns_last_store]
    jne .load
    cmp eax,[ns_last_var]
    je ns_next
.load:
    push rax
    nsraw 0x41,0x8b,0x87
    pop rax
    shl eax,2
    stosd
    jmp ns_next
.number:
    call ns_literal
    mov dword [ns_form],NS_LITERAL
    mov [ns_upper],eax
    push rax
    nsraw 0xb8
    pop rax
    stosd
    ret
.paren:
    call ns_next
    call ns_expr
    ns_need TOKEN_RPAREN
    ret
.rand:
    mov byte [ns_has_draw],1
    call ns_next
    ns_need TOKEN_LPAREN
    ns_need TOKEN_RPAREN
    ; Inline the buffered draw. Only the block boundary enters the SIMD refill.
    nsraw 0x41,0x81,0xfe
    mov eax,624
    stosd
    nsraw 0x72,0x05
    ns_call ns_rt_refill
    nsraw 0x43,0x8b,0x84,0xb7
    mov eax,NS_TEMPERED
    stosd
    nsraw 0x41,0xff,0xc6
    mov dword [ns_form],NS_DRAW
    ret
.query:
    inc dword [ns_reads]
    push rax
    call ns_next
    ns_need TOKEN_LPAREN
    call ns_expr
    ns_need TOKEN_RPAREN
    nsraw 0xbe
    pop rax
    stosd
    cmp dword [ns_form],NS_LITERAL
    jne .check_mask
    cmp dword [ns_upper],0
    jne .check_mask
    mov dword [ns_form],NS_ZERO_QUERY
    jmp .ordinary_lookup
.check_mask:
    cmp dword [ns_form],NS_MASKED
    mov dword [ns_form],0
    jne .ordinary_lookup
    imul edx,eax,20
    mov ecx,[ns_mask]
    cmp ecx,[ns_meta+24+rdx]
    jae .ordinary_lookup
    mov [ns_lookup_query],eax
    mov dword [ns_form],NS_LOOKUP
.ordinary_lookup:
    cmp dword [ns_saved_index],0
    je .lookup
    nsraw 0x53                      ; preserve update slot across a rebuild
    ns_call ns_rt_get
    nsraw 0x5b
    jmp .looked_up
.lookup:
    ns_call ns_rt_get
.looked_up:
    mov dword [ns_upper],-1         ; empty queries can return UINT32_MAX
    ret

; eax is the written column. UINT32_MAX denotes the full domain.
ns_record_upper:
    mov edx,[ns_upper]
    cmp edx,[ns_field_upper+rax*4]
    jbe .done
    mov [ns_field_upper+rax*4],edx
.done: ret

ns_block:
    inc qword [ns_nesting]
    cmp qword [ns_nesting],64
    ja ns_abort
.loop:
    mov al,[current_token]
    cmp al,TOKEN_EOF
    je .done
    cmp al,TOKEN_RBRACE
    je .done
    cmp al,TOKEN_RETURN
    jne .not_return
    cmp byte [ns_main_body],1
    jne ns_abort
    cmp qword [ns_nesting],1
    jne ns_abort
    jmp .done
.not_return:
    cmp al,TOKEN_LET
    je .let
    cmp al,TOKEN_FOR
    je .for
    cmp al,TOKEN_PRINT
    je .print
    ns_word ns_kw_seed,.seed
    ns_word ns_kw_put,.put
    ns_word ns_kw_del,.delete
    ns_word ns_kw_each,.each
    ns_word ns_kw_dump,.dump
    ns_word ns_kw_batch,.batch
    ns_word ns_store,.update
    cmp byte [current_token],TOKEN_IDENT
    jne ns_abort
    call ns_var
    test eax,eax
    js ns_abort
    push rax
    call ns_next
    mov qword [scatter_let],0
    jmp .assign
.let:
    mov [scatter_let],rdi
    call ns_next
    call ns_newvar
    push rax
    ; A recycled stack slot is not a binding until its initializer has
    ; finished. Otherwise eliding a scoped store changes a later self-read.
    dec qword [ns_nvar]
    ns_need TOKEN_ASSIGN
    call ns_expr
    inc qword [ns_nvar]
    jmp .store_var
.assign:
    ns_need TOKEN_ASSIGN
    call ns_expr
.store_var:
    nsraw 0x41,0x89,0x87
    pop rax
    mov [ns_last_var],eax
    shl eax,2
    stosd
    mov [ns_last_store],rdi
    cmp dword [ns_form],NS_MASKED
    jne .not_masked
    mov eax,[ns_mask]
    mov [scatter_let_mask],eax
    jmp .loop
.not_masked:
    mov qword [scatter_let],0
    jmp .loop
.seed:
    call ns_next
    call ns_expr
    ns_call ns_rt_seed
    jmp .loop
.print:
    push rdi
    call ns_print
    pop rax
    cmp rax,[ns_drift_print]
    jne .loop
    cmp dword [ns_form],NS_ZERO_QUERY
    jne .loop
    mov [ns_drift_end],rdi
    jmp .loop
.put:
    inc dword [ni_puts]
    mov [ni_begin],rdi
    mov dword [ni_calls],0
    call ns_next
    call ns_index
    cmp dword [ns_form],NS_COUNTER
    sete [nf_counter]
    je .idx_ok
    mov qword [ni_start],0
.idx_ok:
    nsraw 0x50
    ns_need TOKEN_ASSIGN
    ns_need TOKEN_LPAREN
    xor ebp,ebp
.args:
    mov [ni_fields+rbp*8],rdi
    call ns_expr
    mov rax,rdi
    sub rax,[ni_fields+rbp*8]
    mov [ni_size+rbp*4],eax
    mov eax,[ns_form]
    mov [ni_form+rbp*4],eax
    mov eax,[ns_factor]
    mov [ni_factor+rbp*4],eax
    mov eax,[ns_addend]
    mov [ni_addend+rbp*4],eax
    mov eax,[ns_upper]
    mov [ni_upper+rbp*4],eax
    mov eax,ebp
    call ns_record_upper
    nsraw 0x50
    inc ebp
    cmp ebp,[ns_meta]
    je .put_done
    ns_need TOKEN_COMMA
    jmp .args
.put_done:
    ns_need TOKEN_RPAREN
    cmp dword [ni_calls],0
    je .no_calls
    mov qword [ni_start],0
.no_calls:
    ns_call ns_rt_put
    nsraw 0x48,0x81,0xc4
    lea eax,[rbp*8+8]
    stosd
    mov [ni_end],rdi
    jmp .loop
.delete:
    mov dword [ns_deletes],1
    call ns_next
    call ns_index
    nsraw 0x89,0xc3
    ns_call ns_rt_remove
    jmp .loop
.update:
    mov [scatter_start],rdi
    mov qword [scatter_end],0
    call ns_index
    mov eax,[ns_upper]
    cmp dword [ns_form],NS_LITERAL
    jne .multiple
    cmp eax,NS_SLOTS
    jae .multiple
    cmp dword [ns_write_slot],-1
    je .record_slot
    cmp eax,[ns_write_slot]
    je .slot_done
.multiple:
    mov eax,NS_SLOTS
.record_slot:
    mov [ns_write_slot],eax
.slot_done:
    mov byte [stream_pair],0
    cmp dword [ns_form],NS_INPUT
    jne .ordinary_index
    mov byte [stream_pair],1
    jmp .index_ready
.ordinary_index:
    call ns_scatter_index
.index_ready:
    nsraw 0x89,0xc3                ; ebx survives arithmetic and RNG refills
    ns_need TOKEN_DOT
    call ns_field
    bts [ns_written],eax
    push rax
    ns_need TOKEN_ASSIGN
    mov dword [ns_saved_index],1
    call ns_expr
    mov dword [ns_saved_index],0
    cmp byte [stream_pair],0
    je .random_pair
    cmp dword [ns_form],NS_INPUT
    je .value_ready
    jmp .not_scatter
.random_pair:
    mov dword [scatter_value],-1
    cmp dword [ns_form],NS_DRAW
    je .value_ready
    cmp dword [ns_form],NS_MASKED
    jne .not_scatter
    mov eax,[ns_mask]
    mov [scatter_value],eax
    jmp .value_ready
.not_scatter:
    mov qword [scatter_start],0
.value_ready:
    pop rax
    call ns_record_upper
    ; At this point ns_rejected contains precisely the fields exposed to
    ; query keys. Motion analysis adds its own restrictions only after parsing.
    bt [ns_rejected],eax
    jnc .payload_only
    ; Only the score changes. Group and tie were checked when inserted.
    cmp dword [ns_meta+4],1
    jne .general_update
    cmp dword [ns_meta+24],1
    jne .general_update
    cmp eax,[ns_meta+12]
    jne .general_update
    cmp eax,[ns_meta+8]
    je .general_update
    cmp eax,[ns_meta+16]
    je .general_update
    ; An all-dirty index observes only the column at the next rebuild.
    ; Inline a bounded live-slot store. Misses use the checked helper.
    push rax
    lea rsi,[ns_dense_store]
    mov ecx,ns_dense_store.column-ns_dense_store
    rep movsb
    pop rax
    shl eax,19
    add eax,NS_COL
    stosd
    nsraw 0xeb,0x05
    ns_call ns_rt_score
    mov dword [scatter_target],-1
    mov [scatter_end],rdi
    jmp .loop
.general_update:
    push rax
    nsraw 0xb9
    pop rax
    stosd
    ns_call ns_rt_update
    jmp .loop
.payload_only:
    mov [scatter_target],eax
    push rax
    nsraw 0xb9
    pop rax
    stosd
    ns_call ns_rt_store_payload
    mov [scatter_end],rdi
    jmp .loop
.each:
    mov [ns_drift_begin],rdi
    mov qword [ns_drift_print],0
    mov qword [ns_drift_end],0
    call ns_next
    call ns_store_name
    ns_need TOKEN_DOT
    call ns_field
    mov ebp,eax
    bts [ni_bulk],ebp
    mov dword [ns_field_upper+rbp*4],-1
    ns_need TOKEN_PLUS_ASSIGN
    call ns_field
    push rax
    nsraw 0xbf
    mov eax,ebp
    stosd
    nsraw 0xbe
    pop rax
    stosd
    bts [ns_sources],eax
    mov edx,[ns_meta+NS_RATES+rbp*4]
    cmp edx,-1
    je .set_rate
    cmp edx,eax
    je .set_rate
    mov eax,-2
.set_rate:
    mov [ns_meta+NS_RATES+rbp*4],eax
    mov ecx,[ns_nbulk]
    cmp ecx,1024
    jae ns_abort
    lea rdx,[ns_blob]
    mov rax,rdi
    sub rax,rdx
    inc eax
    mov [ns_bulk_site+rcx*4],eax
    mov [ns_bulk_field+rcx*4],ebp
    inc dword [ns_nbulk]
%ifndef VOID_DISABLE_FUSED_EACH
    ; A single-group score is never deferred. This helper either publishes
    ; the entire key or performs the usual update and full invalidation.
    cmp dword [ns_meta+4],1
    jne .ordinary_each
    cmp dword [ns_meta+24],1
    jne .ordinary_each
    cmp ebp,[ns_meta+12]
    jne .ordinary_each
    cmp ebp,[ns_meta+8]
    je ns_abort
    cmp ebp,[ns_meta+16]
    je ns_abort
    ns_call ns_rt_each_score
    mov [ns_drift_print],rdi
    jmp .loop
.ordinary_each:
%endif
    ns_call ns_rt_each
    xor ecx,ecx
.dirty:
    cmp ecx,[ns_meta+4]
    je .loop
    imul edx,ecx,20
    lea rsi,[ns_meta+8]
    cmp ebp,[rsi+rdx]
    je ns_abort
    cmp ebp,[rsi+rdx+8]
    je ns_abort
    cmp ebp,[rsi+rdx+4]
    jne .skip_dirty
    nsraw 0x41,0xc6,0x87
    lea eax,[rcx+NS_DIRTY]
    stosd
    mov al,2                     ; invalidate every block after a bulk score write
    stosb
.skip_dirty:
    inc ecx
    jmp .dirty
.dump:
    call ns_next
    call ns_store_name
    cmp byte [current_token],TOKEN_EOF
    je .dump_ok
    cmp byte [ns_main_body],1
    jne ns_abort
    cmp qword [ns_nesting],1
    jne ns_abort
    cmp byte [current_token],TOKEN_RETURN
    je .dump_ok
    cmp byte [current_token],TOKEN_RBRACE
    jne ns_abort
.dump_ok:
    nsraw 0xe8
    mov [ns_dump_site],rdi
    add rdi,4
    jmp .loop
.for:
    inc qword [ns_r9_barriers]     ; nested counter may use r9
    push qword [ns_nvar]
    call ns_next
    call ns_newvar
    push rax
    ns_need TOKEN_IN
    mov qword [ni_start],0
    cmp qword [ns_nesting],1
    jne .start
    mov [ni_start],rdi
    mov eax,[rsp]
    mov [ni_var],eax
.start:
    ; The counter is initialized by the lower bound, before the upper
    ; bound is evaluated. Hide it only while parsing its own initializer.
    dec qword [ns_nvar]
    call ns_expr
    inc qword [ns_nvar]
    cmp dword [ns_form],NS_LITERAL
    jne .reject_start
    cmp dword [ns_upper],0
    je .start_ok
.reject_start:
    mov qword [ni_start],0
.start_ok:
    nsraw 0x41,0x89,0x87
    mov eax,[rsp]
    shl eax,2
    stosd
    ns_need TOKEN_DOT
    ns_need TOKEN_DOT
    call ns_expr
    mov qword [nf_header],0
    cmp qword [ni_start],0
    je .not_input_bound
    cmp dword [ns_form],NS_INPUT
    jne .not_input_bound
    mov [nf_header],rdi
.not_input_bound:
    mov eax,[ns_upper]
    mov [ni_count],eax
    dec eax
    cmp eax,NS_SLOTS
    jae .reject_end
    cmp dword [ns_form],NS_LITERAL
    je .end_ok
.reject_end:
    mov qword [ni_start],0
.end_ok:
    nsraw 0x50
    ns_need TOKEN_LBRACE
    nsraw 0x90                      ; reserve space for register-trip header
    push rdi
    nsraw 0x41,0x8b,0x87
    mov eax,[rsp+8]
    shl eax,2
    stosd
    nsraw 0x3b,0x04,0x24,0x0f,0x83
    push rdi
    add rdi,4
    mov rax,[rsp+16]
    mov byte [ns_var_used+rax],0
    push qword [ns_r9_barriers]
    mov qword [scatter_end],0
    call ns_block
    ns_need TOKEN_RBRACE
    mov rdx,[rsp+8]
    call nf_observe
%ifndef VOID_DISABLE_INITIAL_FILL
    mov rdx,[rsp+8]
    add rdx,4
    call ns_try_init
    jnc .keep_loop
    add rsp,32
    pop qword [ns_nvar]
    jmp .loop
.keep_loop:
%endif
    pop rcx
%ifndef VOID_DISABLE_DRIFT
    ; Entire loop body is a single score update followed by print(q(0)).
    ; Leave the two column immediates and the ordinary unsigned range guard
    ; in place. At body entry eax=start and [rsp]=end.
    cmp rdi,[ns_drift_end]
    jne .not_drift
    cmp dword [ns_meta+NS_PLAN+4],0
    jne .not_drift
    mov rdx,[rsp]
    add rdx,4
    cmp rdx,[ns_drift_begin]
    jne .not_drift
    mov rax,[rsp+16]
    cmp byte [ns_var_used+rax],0
    jne .not_drift
    mov rdi,[ns_drift_print]
    sub rdi,5
    nsraw 0x44,0x8b,0x0c,0x24,0x41,0x29,0xc1
    inc dword [ns_ndrift]
    ns_call ns_rt_drift
    mov qword [ns_drift_end],0
    mov qword [ns_drift_print],0
    mov qword [ns_last_store],0
    jmp .patch_for_exit
.not_drift:
%endif
    cmp rcx,[ns_r9_barriers]
    jne .ordinary_counter
    mov rax,[rsp+16]
    cmp byte [ns_var_used+rax],0
    jne .ordinary_counter
    ; The scoped counter has no reads or writes in the body. Compute the
    ; unsigned trip count once. JBE skips both empty and reversed ranges.
    mov rdx,[rsp]
    sub rdx,ns_reg_header_end-ns_reg_header
    lea rcx,[rdx+1]
    cmp rcx,[rsp+8]
    jne ns_abort
    push rdi
    mov rdi,rdx
    lea rsi,[ns_reg_header]
    mov ecx,ns_reg_header_end-ns_reg_header
    rep movsb
    pop rdi
    shl eax,2
    mov [rdx+ns_reg_slot-ns_reg_header],eax
%ifndef VOID_DISABLE_SCATTER
    mov rdx,[rsp]
    add rdx,4
    call ns_try_scatter
    jc .patch_for_exit
%endif
    nsraw 0x41,0xff,0xc9,0x0f,0x85 ; dec r9d / jnz body
    mov rax,[rsp]
    sub rax,rdi
    stosd
    jmp .patch_for_exit
.ordinary_counter:
    nsraw 0x41,0xff,0x87
    mov eax,[rsp+16]
    shl eax,2
    stosd
    nsraw 0xe9
    mov rax,[rsp+8]
    sub rax,rdi
    sub eax,4
    stosd
.patch_for_exit:
    pop rdx
    mov rax,rdi
    sub rax,rdx
    sub eax,4
    mov [rdx],eax
    nsraw 0x48,0x83,0xc4,0x08
    cmp rdx,[nf_exit]
    jne .end_range
    mov [nf_end],rdi
.end_range:
    add rsp,16
    pop qword [ns_nvar]
    jmp .loop
.batch:
    call ns_next
    call ns_expr
    nsraw 0x50
    push rdi
    nsraw 0x83,0x3c,0x24,0x00,0x0f,0x84
    push rdi
    add rdi,4
    call ns_print
    cmp dword [ns_form],NS_LOOKUP
    jne .scalar_batch
    ; Replace only this loop. Count was evaluated once, before its body.
    mov rdi,[rsp+8]
    add rsp,16
    nsraw 0x59,0xbe
    mov eax,[ns_lookup_query]
    stosd
    nsraw 0xba
    mov eax,[ns_mask]
    stosd
    ns_call ns_rt_batch
    jmp .loop
.scalar_batch:
    nsraw 0xff,0x0c,0x24,0xe9
    mov rax,[rsp+8]
    sub rax,rdi
    sub eax,4
    stosd
    pop rdx
    mov rax,rdi
    sub rax,rdx
    sub eax,4
    mov [rdx],eax
    add rsp,8
    nsraw 0x48,0x83,0xc4,0x08
    jmp .loop
.done:
    dec qword [ns_nesting]
    ret
ns_index:
    call ns_store_name
    ns_need TOKEN_LBRACKET
    call ns_expr
    ns_need TOKEN_RBRACKET
    ret
ns_print:
    inc qword [ns_r9_barriers]
    ns_need TOKEN_PRINT
    ns_need TOKEN_LPAREN
    call ns_expr
    ns_need TOKEN_RPAREN
    nsraw 0x41,0xff,0xd5
    ret

; With one query, the group, ranking and tie columns are constants at every
; insert, delete and rebuild. Bind them once, in the copied runtime routine.
ns_single_key:
    mov edx,[r15+rbx*4+NS_COL]
.group equ $-4
    cmp edx,strict dword 0
.limit equ $-4
    jae .invalid
    lea r10,[r15+rdx*8+NS_BEST]
    mov eax,[r15+rbx*4+NS_COL]
.score equ $-4
    xor eax,strict dword 0
.direction equ $-4
    shl rax,32
    mov edx,[r15+rbx*4+NS_COL]
.tie equ $-4
    cmp edx,-1
    je .invalid
    or rax,rdx
    ret
.invalid:
    jmp r12
.end:
%if ns_single_key.end-ns_single_key > ns_rt_init_plans-ns_rt_key
    %error Single-query key exceeds the generic routine
%endif
ns_bind_key:
    push rdi
    lea rdi,[ns_blob+ns_rt_key-ns_rt]
    mov rdx,rdi
    lea rsi,[ns_single_key]
    mov ecx,ns_single_key.end-ns_single_key
    rep movsb
%macro ns_bind_column 2
    imul eax,[ns_meta+8+%2],NS_SLOTS*4
    add eax,NS_COL
    mov [rdx+%1-ns_single_key],eax
%endmacro
    imul eax,[ns_meta+12],NS_SLOTS*4
    add eax,NS_COL
    mov [ns_blob+ns_rt_min_range.score-ns_rt],eax
    mov [ns_blob+ns_rt_score.load-ns_rt],eax
    mov [ns_blob+ns_rt_score.store-ns_rt],eax
    imul eax,[ns_meta+16],NS_SLOTS*4
    add eax,NS_COL
    mov [ns_blob+ns_rt_min_range.tie-ns_rt],eax
    mov [ns_blob+ns_rt_score.tie-ns_rt],eax
    ns_bind_column ns_single_key.group,0
    ns_bind_column ns_single_key.score,4
    ns_bind_column ns_single_key.tie,8
    mov eax,[ns_meta+20]
    mov [rdx+ns_single_key.direction-ns_single_key],eax
    mov eax,[ns_meta+24]
    mov [rdx+ns_single_key.limit-ns_single_key],eax
    pop rdi
    ret

ns_dense_store:
    cmp byte [r15+NS_DIRTY],2
    jne .slow
    cmp ebx,[r15+NS_COUNT]
    jae .slow
    cmp byte [r15+rbx+NS_LIVE],0
    je .slow
    mov [r15+rbx*4+NS_COL],eax
.column equ $-4
    jmp short $+7
.slow:

ns_reg_header:
    mov r9d,[rsp]
    sub r9d,[r15+0x12345678]
ns_reg_slot equ $-4
    db 0x0f,0x86
ns_reg_header_end:
%if ns_reg_header_end-ns_reg_header != 13
    %error Register loop header size mismatch
%endif

%include "compiler/state/native_init.inc"

%include "compiler/state/native_scatter.inc"

%include "compiler/state/native_virtual.inc"

%include "compiler/state/native_fold.inc"
