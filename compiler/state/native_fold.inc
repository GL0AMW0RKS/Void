; G10 axis E. If only group winners are observable, replace an append-only
; stream with a reduction. Record the complete loop before lowering it;
; commit after the last possible observer has been parsed.
section .bss
global nf_active
nf_active resb 1
alignb 8
nf_header resq 1
nf_begin resq 1
nf_exit resq 1
nf_end resq 1
nf_counter resb 1
section .text

; rdx points at the ordinary loop exit fixup. No nested or partial body.
nf_observe:
    cmp qword [nf_header],0
    je .no
    cmp qword [ns_nesting],1
    jne .no
    cmp byte [nf_counter],1
    jne .no
    lea rax,[rdx+4]
    cmp rax,[ni_begin]
    jne .no
    cmp rdi,[ni_end]
    jne .no
    cmp dword [ni_puts],1
    jne .no
    cmp dword [ns_meta],3
    jne .no
    cmp dword [ni_form],NS_INPUT
    jne .no
    cmp dword [ni_form+4],NS_INPUT
    jne .no
    cmp dword [ni_form+8],NS_INPUT
    jne .no
    mov rax,[nf_header]
    mov [nf_begin],rax
    mov [nf_exit],rdx
.no:
    ret

nf_commit:
    cmp qword [nf_begin],0
    je .no
    cmp qword [nf_end],0
    je .no
    cmp dword [ni_puts],1
    jne .no
    cmp dword [ns_meta+4],1
    jne .no
    cmp dword [ns_meta+NS_PLAN+4],0
    jne .no
    cmp dword [ns_written],0
    jne .no
    cmp dword [ns_deletes],0
    jne .no
    cmp dword [ns_nbulk],0
    jne .no
    cmp qword [ns_dump_site],0
    jne .no
    ; Each input is consumed even if multiple key roles alias one field.
%macro nf_bind 2
    mov eax,[ns_meta+%2]
    shl eax,2
    mov [ns_blob+ns_rt_fold.%1 %+ 0-ns_rt],al
%ifndef VOID_DISABLE_FOLD_UNROLL
    mov [ns_blob+ns_rt_fold.%1 %+ 1-ns_rt],al
    add al,12
    mov [ns_blob+ns_rt_fold.%1 %+ 2-ns_rt],al
    add al,12
    mov [ns_blob+ns_rt_fold.%1 %+ 3-ns_rt],al
    add al,12
    mov [ns_blob+ns_rt_fold.%1 %+ 4-ns_rt],al
%endif
%endmacro
    nf_bind group,8
    nf_bind score,12
    nf_bind tie,16
%unmacro nf_bind 2
    mov byte [nf_active],1
    ; The answer table is the complete state. All queries still check
    ; bounds, including queries before the initial population.
    mov rdx,[ns_root_count]
    mov eax,[ns_meta+24]
    mov [rdx],eax
    mov byte [ns_blob+ns_rt_get-ns_rt],0xe9
    mov dword [ns_blob+ns_rt_get-ns_rt+1],ns_fold_get-ns_rt_get-5
    push rdi
    mov rdi,[nf_begin]
    mov eax,ns_rt_fold-ns_rt
    call ns_emit_call
    mov al,0xe9
    stosb
    mov rax,[nf_end]
    sub rax,rdi
    sub eax,4
    stosd
    pop rdi
.no:
    ret
