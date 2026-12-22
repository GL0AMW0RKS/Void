; SysV state object only. The unwind frame owns the next word pointer
; and number of remaining u32s. No reference escapes the call.
ns_rt_input:
    mov r10,[r15-16]
    cmp qword [r10+8],0
    je ns_rt_fail
    mov r11,[r10]
    test r11,r11
    jz ns_rt_fail
    mov eax,[r11]
    add qword [r10],4
    dec qword [r10+8]
    ret

; Synthesized from an entire loop of direct input pairs. r9d > 0.
; No query, RNG or external call can intervene. In a large burst the
; final full repair replaces incremental index maintenance. Repeated
; slots retain their last write. Slots and input bounds remain checked.
ns_rt_stream:
    mov ecx,[r15+NS_COUNT]
    cmp ecx,[r15+JT_LIVE]
    jne .scalar
    cmp r9d,16
    jb .scalar
    mov eax,ecx
    shr eax,1
    cmp r9d,eax
    jae .ready
%ifndef VOID_DISABLE_LOCAL_STREAM
    ; On an active block plan, compute the union of touched blocks.
    ; Neither the old score nor the previous winner is needed. The
    ; first subsequent query repairs these blocks via the JIT reducer.
    test byte [r15+NS_ACTIVE],1
    jz .scalar
%else
    jmp .scalar
%endif
.ready:
    mov r10,[r15-16]
    mov rsi,[r10]
    test rsi,rsi
    jz ns_rt_fail
    lea rax,[r9+r9]
    cmp [r10+8],rax
    jb .scalar
    sub [r10+8],rax
    lea rdx,[rsi+rax*4]
    mov [r10],rdx
    mov dword [r15+NS_ORDER],0
    mov edi,[rel ns_rt_min_range.score]
    add rdi,r15
%ifndef VOID_DISABLE_LOCAL_STREAM
    mov eax,ecx
    shr eax,1
    cmp r9d,eax
    jb .local
%endif
    mov byte [r15+NS_DIRTY],2
    inc dword [r15+JT_SCATTER]
%ifndef VOID_DISABLE_STREAM_UNROLL
    lea r10,[rdx-32]
.four:
    ; The dense path has at least 16 pairs. A repeated destination
    ; is legal, so keep every store in program order.
%assign lane 0
%rep 4
    mov ebx,[rsi+lane*8]
    mov eax,[rsi+lane*8+4]
    cmp ebx,ecx
    jae ns_rt_fail
    mov [rdi+rbx*4],eax
%assign lane lane+1
%endrep
%undef lane
    add rsi,32
    cmp rsi,r10
    jbe .four
    cmp rsi,rdx
    je .done
%endif
.batch:
    mov ebx,[rsi]
    mov eax,[rsi+4]
    cmp ebx,ecx
    jae ns_rt_fail
    mov [rdi+rbx*4],eax
    add rsi,8
    cmp rsi,rdx
    jb .batch
.done:
    ret
%ifndef VOID_DISABLE_LOCAL_STREAM
.local:
    or byte [r15+NS_DIRTY],1
    lea r10,[r15+NS_BEST]
    mov r11d,[r10+NS_PENDING]
    mov r8d,-1
.mark:
    mov ebx,[rsi]
    mov eax,[rsi+4]
    cmp ebx,ecx
    jae ns_rt_fail
    mov [rdi+rbx*4],eax
    shr ebx,NS_BLOCK_SHIFT
    cmp ebx,r8d
    je .advance
    mov r8d,ebx
    cmp byte [r10+rbx+NS_BLOCK_QUEUED],0
    jne .advance
    mov byte [r10+rbx+NS_BLOCK_QUEUED],1
    mov [r10+r11*4+NS_QUEUE],ebx
    inc r11d
.advance:
    add rsi,8
    cmp rsi,rdx
    jb .mark
    mov [r10+NS_PENDING],r11d
    ret
%endif
.scalar:
    call ns_rt_input
    mov ebx,eax
    call ns_rt_input
    call ns_rt_score
    dec r9d
    jnz .scalar
    ret

; eax = N, exactly three words per inserted row. Failure before consumption
; is equivalent because rows are private, the body has no other effects
; and the stream is borrowed by value. Never publish partially reduced data.
ns_rt_fold:
    test eax,eax
    jz .done
    cmp eax,NS_SLOTS
    ja ns_rt_fail
    mov r10,[r15-16]
    mov r11,[r10]
    test r11,r11
    jz ns_rt_fail
    lea rcx,[rax+rax*2]
    cmp [r10+8],rcx
    jb ns_rt_fail
    sub [r10+8],rcx
    lea rdi,[r11+rcx*4]
    mov [r10],rdi
    lea rsi,[r15+NS_BEST]
    mov r8d,[rel ns_rt_metadata+20]
    mov r9d,[rel ns_rt_metadata+24]
%macro nf_row 1
    mov ecx,[byte r11+4]
.group%1 equ $-1
    mov eax,[byte r11+4]
.score%1 equ $-1
    mov edx,[byte r11+4]
.tie%1 equ $-1
    cmp ecx,r9d
    jae ns_rt_fail
    cmp edx,-1
    je ns_rt_fail
    xor eax,r8d
    shl rax,32
    or rax,rdx
    mov rdx,[rsi+rcx*8]
    cmp rax,rdx
    cmova rax,rdx
    mov [rsi+rcx*8],rax
%endmacro
%ifndef VOID_DISABLE_FOLD_UNROLL
    ; Bound the vector of four reads before changing any slot. Each
    ; comparison follows the previous store, even for duplicate groups.
    lea r10,[rdi-48]
    cmp r11,r10
    ja .loop
.four:
    nf_row 1
    nf_row 2
    nf_row 3
    nf_row 4
    add r11,48
    cmp r11,r10
    jbe .four
    cmp r11,rdi
    je .done
%endif
.loop:
    nf_row 0
%unmacro nf_row 1
    add r11,12
    cmp r11,rdi
    jb .loop
.done:
    ret

ns_fold_get:
    cmp eax,[rel ns_rt_metadata+24]
    jae ns_rt_fail
    mov eax,eax
    mov eax,[r15+rax*8+NS_BEST]
    ret
