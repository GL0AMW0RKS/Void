; A loop containing only t[rand()%P].field = rand() [% Q], with an
; optional scoped let for the index. Both draws are consumed even when
; the second mask is zero. P and Q are powers of two, checked by ns_term.
section .bss
scatter_let resq 1
scatter_let_mask resd 1
scatter_start resq 1
scatter_end resq 1
scatter_index resd 1
scatter_value resd 1
scatter_target resd 1
stream_pair resb 1
section .text

; Keep only an immediately preceding local binding whose value remains
; in eax. A read from an outer scope or any expression with emitted
; instructions cannot be elided as a local temporary.
ns_scatter_index:
    cmp dword [ns_form],NS_MASKED
    jne .local
    mov eax,[ns_mask]
    mov [scatter_index],eax
    ret
.local:
    cmp rdi,[scatter_start]
    jne .reject
    cmp rdi,[ns_last_store]
    jne .reject
    mov rax,[scatter_let]
    mov [scatter_start],rax
    mov eax,[scatter_let_mask]
    mov [scatter_index],eax
    ret
.reject:
    mov qword [scatter_start],0
    ret

; rdx = first byte of the body, rdi = exclusive end. Only a checked
; single-score or non-key update records an end marker.
ns_try_scatter:
    cmp rdx,[scatter_start]
    jne .no
    cmp rdi,[scatter_end]
    jne .no
    cmp byte [stream_pair],0
    je .random
%ifndef VOID_DISABLE_STREAM
    cmp dword [scatter_target],-1
    jne .no
    mov rdi,rdx
    ns_call ns_rt_stream
    jmp .done
%else
    jmp .no
%endif
.random:
    mov rdi,rdx
    nsraw 0xbf                         ; slot mask
    mov eax,[scatter_index]
    stosd
    nsraw 0xbe                         ; value mask
    mov eax,[scatter_value]
    stosd
    nsraw 0x41,0xbb                    ; field or -1 for score
    mov eax,[scatter_target]
    stosd
    ns_call ns_rt_scatter
.done:
    mov qword [ns_last_store],0
    mov qword [scatter_end],0
    mov qword [scatter_let],0
    stc
    ret
.no:
    clc
    ret
