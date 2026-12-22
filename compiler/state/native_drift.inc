; Observe a single dense score column under repeated wrapping additions.
; Input edi=score column, esi=increment column, r9d=nonzero trip count.
; Frame: score/delta pointers, current (slope,intercept), delta pair,
; remaining steps, and original column indices for the general loop.
ns_rt_drift:
    sub rsp,48
    mov [rsp+32],r9d
    mov [rsp+36],edi
    mov [rsp+40],esi
    mov al,0
.cache_flag equ $-1
    mov [rsp+44],al
    cmp r9d,4
    jae .check_columns
    ; A later short loop must advance the cached progression too.
    cmp al,2
    jb .ordinary
    cmp dword [r15+NS_DRIFT],-1
    je .ordinary
.check_columns:
    cmp edi,esi
    je .ordinary
    mov ecx,[r15+NS_COUNT]
    cmp ecx,2048
    jb .ordinary
    cmp ecx,[r15+JT_LIVE]
    jne .ordinary
    shl edi,19
    shl esi,19
    lea rdi,[r15+rdi+NS_COL]
    lea rsi,[r15+rsi+NS_COL]
    mov [rsp],rdi
    mov [rsp+8],rsi
    cmp byte [rsp+44],0
    je .verify
    mov eax,[rsp+40]
    cmp eax,[r15+NS_DRIFT]
    jne .verify
    cmp ecx,[r15+NS_DRIFT+4]
    jne .verify
    movdqu xmm0,[r15+NS_DRIFT+8]
    movdqu [rsp+16],xmm0
%ifdef VOID_SHAPE_TRACE
    add dword [r15+JT_SCATTER],65536
%endif
    jmp .verified
.verify:
    call ns_drift_check
    jnc .ordinary
    mov [rsp+16],eax
    mov [rsp+20],edx
    mov rdi,[rsp+8]
    call ns_drift_check
    jnc .ordinary
    mov [rsp+24],eax
    mov [rsp+28],edx
.verified:
%ifdef VOID_SHAPE_TRACE
    inc dword [r15+JT_SCATTER]
%endif
.step:
    mov eax,[rsp+24]
    mov edx,[rsp+28]
    add [rsp+16],eax
    add [rsp+20],edx
    mov eax,[rsp+16]
    mov edx,[rsp+20]
    cmp dword [rel ns_rt_metadata+20],0
    je .min
    neg eax
    not edx
.min:
    call ns_drift_argmin
    call r13
    dec dword [rsp+32]
    jnz .step
    ; Mode 2 proves the only observer outside these loops is dump.
    ; Intermediate index roots remain invalid even if ties change.
    cmp byte [rsp+44],0
    je .materialize
    mov eax,[rsp+40]
    mov [r15+NS_DRIFT],eax
    mov eax,[r15+NS_COUNT]
    mov [r15+NS_DRIFT+4],eax
    movdqu xmm0,[rsp+16]
    movdqu [r15+NS_DRIFT+8],xmm0
    cmp byte [rsp+44],2
    jae .done
.materialize:
    mov rdi,[rsp]
    mov eax,[rsp+16]
    mov edx,[rsp+20]
    call ns_drift_write
.done:
    mov byte [r15+NS_DIRTY],2
    mov dword [r15+NS_ORDER],0
    add rsp,48
    ret
.ordinary:
    mov dword [r15+NS_DRIFT],-1
.fallback:
    mov edi,[rsp+36]
    mov esi,[rsp+40]
    call ns_rt_each_score
    xor esi,esi
    xor eax,eax
    call ns_rt_get
    call r13
    dec dword [rsp+32]
    jnz .fallback
    add rsp,48
    ret

ns_drift_flush:
    cmp byte [rel ns_rt_drift.cache_flag],2
    jne .return
    cmp dword [r15+NS_DRIFT],-1
    je .return
    mov edi,[rel ns_rt_min_range.score]
    add rdi,r15
    mov eax,[r15+NS_DRIFT+8]
    mov edx,[r15+NS_DRIFT+12]
    jmp ns_drift_write
.return:
    ret

ns_drift_write:
    call ns_drift_lanes
    mov ecx,[r15+NS_COUNT]
    mov esi,ecx
    and esi,-4
    xor ebx,ebx
.store:
    movdqu [rdi+rbx*4],xmm0
    paddd xmm0,xmm1
    add ebx,4
    cmp ebx,esi
    jb .store
.tail:
    cmp ebx,ecx
    jae .return
    movd [rdi+rbx*4],xmm0
    psrldq xmm0,4
    inc ebx
    jmp .tail
.return:
    ret

; xmm0 = b+a*[0,1,2,3]; xmm1 = broadcast(4*a).
ns_drift_lanes:
    movd xmm0,edx
    lea ebx,[rdx+rax]
    movd xmm1,ebx
    punpckldq xmm0,xmm1
    lea ebx,[rdx+rax*2]
    movd xmm2,ebx
    add ebx,eax
    movd xmm1,ebx
    punpckldq xmm2,xmm1
    punpcklqdq xmm0,xmm2
    lea ebx,[rax*4]
    movd xmm1,ebx
    pshufd xmm1,xmm1,0
    ret

; No sampling: check every row, including the final 1..3 lanes.
ns_drift_check:
    mov edx,[rdi]
    mov eax,[rdi+4]
    sub eax,edx
    call ns_drift_lanes
    mov ecx,[r15+NS_COUNT]
    mov esi,ecx
    and esi,-4
    xor ebx,ebx
.check:
    movdqu xmm2,[rdi+rbx*4]
    pcmpeqd xmm2,xmm0
    pmovmskb r8d,xmm2
    cmp r8d,65535
    jne .no
    paddd xmm0,xmm1
    add ebx,4
    cmp ebx,esi
    jb .check
.tail:
    cmp ebx,ecx
    je .yes
    movd r8d,xmm0
    cmp [rdi+rbx*4],r8d
    jne .no
    psrldq xmm0,4
    inc ebx
    jmp .tail
.yes:
    stc
    ret
.no:
    clc
    ret

; Find min_i (a*i+b) mod 2^32. At each level reverse the finite
; progression if needed to make a <= m/2. Within each run between
; wraps the minimum is its first value. Subsequent runs start at
; (b-j*m) mod a for j=1..floor((a*(n-1)+b)/m). Recurse on that
; progression with modulus a, which halves at least once per level.
ns_drift_argmin:
    push rax
    push rdx
    mov r8d,eax
    mov r9d,edx
    mov ecx,[r15+NS_COUNT]
    mov r10,0x100000000
    mov r11d,-1
.level:
    lea rax,[r8+r8]
    cmp rax,r10
    jbe .ascending
    lea eax,[rcx-1]
    imul rax,r8
    add rax,r9
    xor edx,edx
    div r10
    mov r9,rdx
    neg r8
    add r8,r10
.ascending:
    cmp r9d,r11d
    cmovb r11d,r9d
    test r11d,r11d
    jz .recover
    lea eax,[rcx-1]
    imul rax,r8
    add rax,r9
    cmp rax,r10
    jb .recover
    xor edx,edx
    div r10
    mov ecx,eax
    mov rax,r10
    sub rax,r9
    xor edx,edx
    div r8
    xor r9d,r9d
    test edx,edx
    jz .slope
    mov r9,r8
    sub r9,rdx
.slope:
    mov rax,r10
    mov r10,r8
    xor edx,edx
    div r10
    xor r8d,r8d
    test edx,edx
    jz .level
    mov r8,r10
    sub r8,rdx
    jmp .level
.recover:
    pop rdx
    pop rax
    ; Solve a*i = best-b mod 2^32 by dividing out the power of two.
    ; The odd factor has an inverse, doubled in precision five times.
    test eax,eax
    jz .constant
    bsf ecx,eax
    shr eax,cl
    sub r11d,edx
    shr r11d,cl
    mov edi,1
%rep 5
    mov edx,eax
    imul edx,edi
    neg edx
    add edx,2
    imul edi,edx
%endrep
    imul r11d,edi
    mov r8d,-1
    shr r8d,cl
    and r11d,r8d
    inc r8
    jmp .ties
.constant:
    xor r11d,r11d
    mov r8d,1
.ties:
    cmp byte [rel ns_virtual_tie],2
    jne .physical
    ; Winners have indices first+k*period. All but one tie increase
    ; strictly, so compare at most the exception and the first regular
    ; winner. Keep 64 bits for first+period (period may be 2^32).
    mov edx,[rel ns_override_slot]
    mov eax,[r15+JT_BIAS]
    add eax,r11d
    cmp r11d,edx
    je .first_changed
    sub edx,r11d
    dec r8
    test edx,r8d
    jnz .return
    mov edx,[r15+NS_OVERRIDE]
    cmp edx,eax
    cmovb eax,edx
    ret
.first_changed:
    mov eax,[r15+NS_OVERRIDE]
    add r11,r8
    mov ecx,[r15+NS_COUNT]
    cmp r11,rcx
    jae .return
    add r11d,[r15+JT_BIAS]
    cmp r11d,eax
    cmovb eax,r11d
    ret
.physical:
    mov esi,[rel ns_rt_min_range.tie]
    add rsi,r15
    mov ecx,[r15+NS_COUNT]
    mov eax,-1
.next:
    cmp r11,rcx
    jae .return
    mov edx,[rsi+r11*4]
    cmp byte [rel ns_virtual_tie],0
    je .compare
    mov edi,[r15+JT_BIAS]
    add edi,r11d
    xor edx,edi
.compare:
    cmp edx,eax
    cmovb eax,edx
    add r11,r8
    jmp .next
.return:
    ret

; Initial [increment field, rows, score slope and offset, delta slope and offset].
ns_virtual_descriptor: times 6 dd 0
ns_override_slot: dd 0
ns_virtual_tie: db 0
