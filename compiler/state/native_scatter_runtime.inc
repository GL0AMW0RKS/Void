; Nonempty loop. r9d = count, edi/esi = masks, r11d = payload field
; or -1 for the only non-aliased ranking column of a single-group query.
; ns_rt_refill preserves r9-r11, ebx, esi and edi.
ns_rt_scatter:
    mov eax,[r15+NS_COUNT]
    cmp edi,eax
    jae .checked
    cmp eax,[r15+JT_LIVE]
    jne .checked
    cmp r11d,-1
    jne .payload
    ; Rebuilding all summaries is only attractive for broad, long bursts.
    shr eax,1
    cmp r9d,eax
    jb .checked
    shr eax,1
    cmp edi,eax
    jb .checked
    mov byte [r15+NS_DIRTY],2
    mov dword [r15+NS_ORDER],0
    mov r10d,[rel ns_rt_min_range.score]
    add r10,r15
    jmp .dense
.payload:
    mov r10d,r11d
    shl r10d,19
    lea r10,[r15+r10+NS_COL]
.dense:
    inc dword [r15+JT_SCATTER]
.next:
    cmp r14d,624
    jb .available
    call ns_rt_refill
.available:
    cmp r9d,4
    jb .tail
    cmp r14d,616
    ja .tail
    ; Independent loads may overlap. Stores stay in source order even
    ; if all four masked indices designate the same slot.
%assign pair 0
%rep 4
    mov ebx,[r15+r14*4+NS_TEMPERED+pair*8]
    mov eax,[r15+r14*4+NS_TEMPERED+pair*8+4]
    and ebx,edi
    and eax,esi
    mov [r10+rbx*4],eax
%assign pair pair+1
%endrep
%undef pair
    add r14d,8
    sub r9d,4
    jnz .next
    ret
.tail:
    call .pair
    mov [r10+rbx*4],eax
    dec r9d
    jnz .next
    ret
.checked:
    call .pair
    cmp r11d,-1
    jne .store
    push rsi
    call ns_rt_score
    pop rsi
    jmp .advance
.store:
    mov ecx,r11d
    call ns_rt_store_payload
.advance:
    dec r9d
    jnz .checked
    ret
.pair:
    cmp r14d,624
    jb .index
    call ns_rt_refill
.index:
    mov ebx,[r15+r14*4+NS_TEMPERED]
    inc r14d
    and ebx,edi
    cmp r14d,624
    jb .value
    call ns_rt_refill
.value:
    mov eax,[r15+r14*4+NS_TEMPERED]
    inc r14d
    and eax,esi
    ret
