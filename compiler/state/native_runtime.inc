; Position-independent x64 routines copied verbatim to the generated executable.
; r15 = zeroed arena, r14d = next tempered word, r13 = print, r12 = fatal exit.
; Descriptor: field count, query count, then 5 dwords/query: group,score,tie,max,bound.
ns_rt:
ns_rt_metadata equ ns_rt-(NS_RATES+4*NS_FIELDS) ; emitted immediately before ns_rt
ns_rt_seed:
    mov [r15+NS_RNG],eax
    mov ecx,1
.loop:
    mov edx,eax
    shr edx,30
    xor eax,edx
    imul eax,eax,1812433253
    add eax,ecx
    mov [r15+NS_RNG+rcx*4],eax
    inc ecx
    cmp ecx,624
    jb .loop
    mov r14d,ecx
    ret
ns_rt_refill:
    ; MT19937 updates its array in place. Split at the source wrap so
    ; each four-lane group reads exactly the words the scalar loop would.
    lea r8,[r15+NS_RNG]
    mov eax,0x80000000
    movd xmm4,eax
    pshufd xmm4,xmm4,0
    mov eax,0x9908b0df
    movd xmm5,eax
    pshufd xmm5,xmm5,0
    xor ecx,ecx
%macro ns_twist_four 2
%%loop:
    movdqu xmm0,[r8+rcx*4]
    movdqu xmm1,[r8+rcx*4+4]
    pand xmm0,xmm4
    movdqa xmm2,xmm4
    pandn xmm2,xmm1
    por xmm0,xmm2
    pslld xmm1,31
    psrad xmm1,31
    pand xmm1,xmm5
    psrld xmm0,1
    pxor xmm0,xmm1
    movdqu xmm1,[r8+rcx*4+4*(%1)]
    pxor xmm0,xmm1
    movdqu [r8+rcx*4],xmm0
    add ecx,4
    cmp ecx,%2
    jb %%loop
%endmacro
%macro ns_twist_one 2
    mov eax,[r8+rcx*4]
    and eax,0x80000000
    mov edx,%1
    and edx,0x7fffffff
    or eax,edx
    and edx,1
    neg edx
    and edx,0x9908b0df
    shr eax,1
    xor eax,edx
    xor eax,[r8+rcx*4+4*(%2)]
    mov [r8+rcx*4],eax
%endmacro
    ns_twist_four 397,224
.tail_first:
    ns_twist_one [r8+rcx*4+4],397
    inc ecx
    cmp ecx,227
    jb .tail_first
    ns_twist_four -227,623
    ns_twist_one [r8],-227
    xor ecx,ecx
    mov eax,0x9d2c5680
    movd xmm3,eax
    pshufd xmm3,xmm3,0
    mov eax,0xefc60000
    movd xmm4,eax
    pshufd xmm4,xmm4,0
.temper:
    movdqu xmm0,[r8+rcx*4]
    movdqa xmm1,xmm0
    psrld xmm1,11
    pxor xmm0,xmm1
    movdqa xmm1,xmm0
    pslld xmm1,7
    pand xmm1,xmm3
    pxor xmm0,xmm1
    movdqa xmm1,xmm0
    pslld xmm1,15
    pand xmm1,xmm4
    pxor xmm0,xmm1
    movdqa xmm1,xmm0
    psrld xmm1,18
    pxor xmm0,xmm1
    movdqu [r15+NS_TEMPERED+rcx*4],xmm0
    add ecx,4
    cmp ecx,624
    jb .temper
    xor r14d,r14d
    ret
; ebx = slot, esi = query. Compute key and address of cached answer.
ns_rt_key:
    imul ecx,esi,20
    lea r9,[rel ns_rt_metadata+8]
    add r9,rcx
    mov edx,[r9]
    shl edx,19
    lea r8,[r15+rdx+NS_COL]
    mov edx,[r8+rbx*4]
    cmp edx,[r9+16]
    jae ns_rt_fail
    mov ecx,esi
    shl ecx,12
    add ecx,edx
    lea r10,[r15+rcx*8+NS_BEST]
    mov ecx,[r9+4]
    shl ecx,19
    lea r8,[r15+rcx+NS_COL]
    mov eax,[r8+rbx*4]
    xor eax,[r9+12]
    shl rax,32
    mov ecx,[r9+8]
    shl ecx,19
    lea r8,[r15+rcx+NS_COL]
    mov edx,[r8+rbx*4]
    cmp edx,-1
    je ns_rt_fail
    or rax,rdx
    ret
ns_rt_init_plans:
    cmp byte [rel ns_rt_drift.cache_flag],3
    jne .normal
    movdqu xmm0,[rel ns_virtual_descriptor]
    movdqu [r15+NS_DRIFT],xmm0
    mov rax,[rel ns_virtual_descriptor+16]
    mov [r15+NS_DRIFT+16],rax
.normal:
    mov edx,[rel ns_rt_metadata+NS_PLAN]
    mov eax,[rel ns_rt_metadata+NS_PLAN+4]
    and eax,edx
    mov [r15+NS_ACTIVE],eax
    test edx,edx
    jz .done
.next:
    bsf eax,edx
    btr edx,eax
    shl eax,15
    lea rdi,[r15+rax+NS_BEST+NS_PENDING]
    xor eax,eax
    mov ecx,1+NS_BLOCKS/8
    rep stosq
    test edx,edx
    jnz .next
.done: ret

; Queue each changed block once, including nonwinners. The tree is repaired
; lazily on a winning removal. The root cache at offset 0 stays independent.
ns_rt_invalidate:
    mov dword [r15+NS_ORDER],0
    bt dword [rel ns_rt_metadata+NS_PLAN],esi
    jnc .done
    bt dword [rel ns_rt_metadata+NS_PLAN+4],esi
    jc .queue
    ; Count key events, not statements: replacement removes then adds.
    ; Saturate in flat mode. A long write burst stops queue maintenance.
    mov ecx,[r15+rsi*4+NS_CHANGES]
    cmp ecx,NS_SLOTS
    jae .done
    inc ecx
    mov [r15+rsi*4+NS_CHANGES],ecx
    bt dword [r15+NS_ACTIVE],esi
    jnc .done
    add ecx,ecx
    cmp ecx,[r15+NS_COUNT]
    jb .queue
    btr dword [r15+NS_ACTIVE],esi
    inc dword [r15+NS_DEMOTIONS]
    ; The independent root remains valid until a winner is removed.
    ; Any subsequent promotion forces a full rebuild, never a stale repair.
    ret
.queue:
    mov edx,ebx
    shr edx,NS_BLOCK_SHIFT
    cmp byte [r10+rdx+NS_BLOCK_QUEUED],0
    jne .done
    mov byte [r10+rdx+NS_BLOCK_QUEUED],1
    mov ecx,[r10+NS_PENDING]
    mov [r10+rcx*4+NS_QUEUE],edx
    inc dword [r10+NS_PENDING]
.done: ret
ns_rt_remove:
    cmp ebx,[r15+NS_COUNT]
    jae ns_rt_fail
    cmp byte [r15+rbx+NS_LIVE],0
    je ns_rt_fail
    xor esi,esi
.loop:
    call ns_rt_key
    test esi,esi
    jnz .tracked
    mov ecx,eax
    sub ecx,ebx
    cmp ecx,[r15+JT_BIAS]
    je .tracked
    dec dword [r15+JT_OTHER]
    xor [r15+JT_OUTLIER],ebx
.tracked:
ns_remove_hook equ $
    call ns_rt_invalidate
    cmp [r10],rax
    jne .next
    or byte [r15+rsi+NS_DIRTY],1
.next:
    inc esi
    cmp esi,[rel ns_rt_metadata+4]
    jb .loop
    dec dword [r15+JT_LIVE]
    mov byte [r15+rbx+NS_LIVE],0
    ret
ns_rt_add:
    inc dword [r15+JT_LIVE]
    mov byte [r15+rbx+NS_LIVE],1
    lea eax,[rbx+1]
    cmp eax,[r15+NS_COUNT]
    jbe .indices
    mov [r15+NS_COUNT],eax
.indices:
    xor esi,esi
.loop:
    call ns_rt_key
    ; Track a conservative tie = slot + constant invariant. No mutation
    ; of a tie bypasses remove/add, and bulk tie writes are forbidden.
    test esi,esi
    jnz .tracked
    mov ecx,eax
    sub ecx,ebx
    cmp dword [r15+JT_LIVE],1
    jne .compare
    cmp dword [r15+JT_STATE],0
    jne .compare
    mov [r15+JT_BIAS],ecx
.compare:
    cmp ecx,[r15+JT_BIAS]
    je .tracked
    inc dword [r15+JT_OTHER]
    xor [r15+JT_OUTLIER],ebx
.tracked:
ns_add_hook equ $
    call ns_rt_invalidate
    cmp rax,[r10]
    jae .next
    mov [r10],rax
.next:
    inc esi
    cmp esi,[rel ns_rt_metadata+4]
    jb .loop
    ret
ns_rt_put:                       ; resolved after field layout and motion analysis
    db 0xe9
    dd 0
; A payload-only write has no effect on indexes. Preserve the failure
; point of a write to a missing slot, even when the field is never read.
ns_rt_store_payload:
    cmp ebx,[r15+NS_COUNT]
    jae ns_rt_fail
    cmp byte [r15+rbx+NS_LIVE],0
    je ns_rt_fail
    shl ecx,19
    lea rdx,[r15+rcx+NS_COL]
    mov [rdx+rbx*4],eax
    ret
; Single-group score replacement. A dirty flat root will be rebuilt
; before any read, so a burst needs only validated stores after saturation.
ns_rt_score:
    cmp ebx,[r15+NS_COUNT]
    jae ns_rt_fail
    cmp byte [r15+rbx+NS_LIVE],0
    je ns_rt_fail
    mov ecx,[r15+rbx*4+NS_COL]
.load equ $-4
    mov [r15+rbx*4+NS_COL],eax
.store equ $-4
    cmp ecx,eax
    je .done
    cmp byte [r15+NS_DIRTY],2
    je .done
    cmp byte [r15+NS_DIRTY],0
    jne .dirty
    cmp dword [r15+NS_ORDER],0
    je .normal
    ; Only a head moved behind the entire initial run can be consumed.
    ; Other changes relinquish the proof before normal invalidation.
    cmp ebx,[r15+NS_BEST]
    jne .drop
    cmp dword [rel ns_rt_metadata+20],0
    jne .ordered_max
    cmp eax,[r15+NS_COUNT]
    jb .drop
    lea edx,[rbx+1]
    cmp edx,[r15+NS_COUNT]
    jae .drop
    mov [r15+NS_BEST],edx
    mov [r15+NS_BEST+4],edx
    ret
.ordered_max:
    test eax,eax
    jnz .drop
    test ebx,ebx
    jz .drop
    lea edx,[rbx-1]
    mov [r15+NS_BEST],edx
    not edx
    mov [r15+NS_BEST+4],edx
    ret
.drop:
    mov dword [r15+NS_ORDER],0
.normal:
    mov edx,[r15+rbx*4+NS_COL]
.tie equ $-4
    xor ecx,[rel ns_rt_metadata+20]
    shl rcx,32
    or rcx,rdx
    cmp rcx,[r15+NS_BEST]
    jne .candidate
    mov byte [r15+NS_DIRTY],1
    jmp .dirty
.candidate:
    xor eax,[rel ns_rt_metadata+20]
    shl rax,32
    or rax,rdx
    cmp rax,[r15+NS_BEST]
    jae .dirty
    mov [r15+NS_BEST],rax
.dirty:
    test byte [rel ns_rt_metadata+NS_PLAN],1
    jz .done
    test byte [r15+NS_ACTIVE],1
    jnz .queue
    ; Exact counts above the promotion threshold cannot change the
    ; decision while this update keeps the high-water mark unchanged.
    mov ecx,[r15+NS_COUNT]
    shr ecx,4
    cmp [r15+NS_CHANGES],ecx
    jbe .count
    ; A stale flat root after a dense burst already requires a full
    ; rebuild. Skip all further bookkeeping until the next observation.
    cmp byte [r15+NS_DIRTY],0
    je .done
    mov byte [r15+NS_DIRTY],2
    ret
.count:
    inc dword [r15+NS_CHANGES]
.done:
    ret
.queue:
    xor esi,esi
    lea r10,[r15+NS_BEST]
    jmp ns_rt_invalidate
ns_rt_update:                    ; ebx = slot, ecx = field, eax = value
    cmp byte [rel ns_virtual_tie],0
    je .ordinary
    cmp eax,-1
    je ns_rt_fail
    cmp byte [rel ns_virtual_tie],2
    jne .xor
    cmp ebx,[r15+NS_COUNT]
    jae ns_rt_fail
    mov [r15+NS_OVERRIDE],eax
    ret
.xor:
    mov edx,[r15+JT_BIAS]
    add edx,ebx
    xor eax,edx
    jmp ns_rt_store_payload
.ordinary:
    push rcx
    push rax
    call ns_rt_remove
    pop rax
    pop rcx
    shl ecx,19
    lea rdx,[r15+rcx+NS_COL]
    mov [rdx+rbx*4],eax
    jmp ns_rt_add
ns_rt_get:                       ; esi = query, eax = group
    imul ecx,esi,20
    lea r9,[rel ns_rt_metadata+24]
    cmp eax,[r9+rcx]
    jae ns_rt_fail
    push rax
    cmp byte [r15+rsi+NS_DIRTY],0
    je .answer
    mov dword [r15+NS_ORDER],0
    cmp byte [rel ns_group_enabled],0
    je .ordinary
    test byte [r15+NS_DIRTY],2
    jnz .full_group_scan
    cmp dword [r15+GM_READY],2
    jae .group
    cmp dword [r15+NS_COUNT],512
    jb .flat
%ifndef VOID_DISABLE_GROUP_ORDER
%ifndef VOID_DISABLE_GROUP_CHUNKS
%ifndef VOID_DISABLE_DENSE_ORDER
    cmp dword [r15+GM_READY],0
    jne .promote
    call ns_group_dense
    jnc .clean
%ifndef VOID_DISABLE_CYCLIC_ORDER
    call ns_group_cyclic
    jnc .clean
%endif
    lea r9,[rel ns_rt_metadata+24]
    xor ecx,ecx
.promote:
%endif
%endif
%endif
    inc dword [r15+GM_READY]
    cmp dword [r15+GM_READY],2
    jb .flat
    call ns_group_build
    ; A full rebuild establishes correct roots for all existing groups.
    lea r9,[rel ns_rt_metadata+24]
    xor ecx,ecx
.full_group_scan:
    cmp dword [r15+GM_READY],3
    jb .reset_group
    mov dword [r15+GM_READY],0
.reset_group:
    mov qword [r15+GM_ORDER],0
    mov qword [r15+GM_TRIED],0
    mov qword [r15+GM_DIRTY],0
    mov qword [r15+GM_INDEXED],0
    jmp .flat
.group:
    mov eax,[rsp]
    btr [r15+GM_DIRTY],rax
    jnc .unchanged
    cmp dword [r15+GM_READY],3
    jb .bitmap
    cmp dword [r15+GM_READY],GM_STRIDE
    je .bitmap
    bt [r15+GM_ORDER],rax
    jnc .materialize
    mov ebx,[r15+rax*4+GM_HEAD]
    call ns_group_slot_key
    jmp .repaired
.materialize:
    ; No bitmap has been touched in dense mode. Reconstruct it once
    ; from live rows, including all modifications since validation.
    ; Bitmap scans reuse the wrap mask word. Drop cyclic certificates.
    cmp dword [r15+GM_READY],4
    jne .install
    mov qword [r15+GM_ORDER],0
.install:
    mov qword [r15+GM_INDEXED],0
    mov dword [r15+GM_READY],2
    call ns_group_build
    mov eax,[rsp]
.bitmap:
    mov [r15+GM_CURRENT],eax
    inc dword [r15+GM_REPAIRS]
    call ns_group_repair
.repaired:
    mov ecx,[rsp]
    mov [r15+rcx*8+NS_BEST],rax
    cmp qword [r15+GM_DIRTY],0
    je .clean
    jmp .answer
.unchanged:
    inc dword [r15+GM_BYPASS]
    jmp .answer
.ordinary:
    bt dword [rel ns_rt_metadata+NS_PLAN],esi
    jnc .flat
    bt dword [rel ns_rt_metadata+NS_PLAN+4],esi
    jc .blocks
    mov edx,[r15+rsi*4+NS_CHANGES]
    mov dword [r15+rsi*4+NS_CHANGES],0
    test byte [r15+rsi+NS_DIRTY],2
    jnz .bulk
    bt dword [r15+NS_ACTIVE],esi
    jc .blocks
    ; Promote on sparse winner invalidations. Different enter/leave
    ; thresholds prevent oscillation near the crossover.
    mov eax,[r15+NS_COUNT]
    cmp eax,512
    jb .flat
    shr eax,4
    cmp edx,eax
    ja .flat
    bts dword [r15+NS_ACTIVE],esi
    inc dword [r15+NS_PROMOTIONS]
    mov byte [r15+rsi+NS_DIRTY],2
    jmp .blocks
.bulk:
%ifndef VOID_DISABLE_BLOCK_HISTORY
    ; A read-heavy phase after a burst often repeats. Rebuild the active
    ; tree in the first observation instead of scanning and promoting on
    ; consecutive queries. Without fresh sparse repairs the next burst
    ; falls back to flat, even if this prediction was wrong.
    bt dword [r15+NS_ACTIVE],esi
    jnc .flat
    mov eax,esi
    shl eax,15
    cmp dword [r15+rax+NS_BEST+NS_SPARSE],8
    jae .blocks
%endif
    btr dword [r15+NS_ACTIVE],esi
    jnc .flat
    inc dword [r15+NS_DEMOTIONS]
.flat:
    mov ecx,[r9+rcx]
    mov eax,esi
    shl eax,15
    lea rdi,[r15+rax+NS_BEST]
    mov rax,-1
    rep stosq
    xor ebx,ebx
    cmp dword [rel ns_rt_metadata+4],1
    jne .scan
    cmp dword [rel ns_rt_metadata+24],1
    jne .scan
    mov ecx,[r15+NS_COUNT]
    call ns_tune_all
    mov [r15+NS_BEST],rax
    jmp .clean
.scan:
    cmp ebx,[r15+NS_COUNT]
    jae .clean
    cmp byte [r15+rbx+NS_LIVE],0
    je .next
    call ns_rt_key
    cmp rax,[r10]
    jae .next
    mov [r10],rax
.next:
    inc ebx
    jmp .scan
; Binary tournament above the blocks. Leaves outside the live range
; retain UINT64_MAX. Bulk score changes enqueue the entire active prefix.
.blocks:
    mov eax,esi
    shl eax,15
    lea rdi,[r15+rax+NS_BEST]
    test byte [r15+rsi+NS_DIRTY],2
    jnz .rebuild
    cmp dword [rdi+NS_SPARSE],8
    jae .pending
    inc dword [rdi+NS_SPARSE]
    jmp .pending
.rebuild:
    mov dword [rdi+NS_SPARSE],0
    mov eax,[r15+NS_COUNT]
    add eax,(1 << NS_BLOCK_SHIFT)-1
    shr eax,NS_BLOCK_SHIFT
    mov [rdi+NS_PENDING],eax
    xor ecx,ecx
.all_blocks:
    cmp ecx,eax
    jae .pending
    mov [rdi+rcx*4+NS_QUEUE],ecx
    inc ecx
    jmp .all_blocks
.pending:
    mov ecx,[rdi+NS_PENDING]
    test ecx,ecx
    jz .root
    dec ecx
    mov [rdi+NS_PENDING],ecx
    mov r11d,[rdi+rcx*4+NS_QUEUE]
    mov byte [rdi+r11+NS_BLOCK_QUEUED],0
    mov ebx,r11d
    shl ebx,NS_BLOCK_SHIFT
    add r11d,NS_BLOCKS
    cmp dword [rel ns_rt_metadata+4],1
    jne .generic
    lea ecx,[rbx+(1 << NS_BLOCK_SHIFT)]
    call ns_tune_range
    mov [rdi+r11*8],rax
    jmp .parent
.generic:
    mov qword [rdi+r11*8],-1
.row:
    cmp byte [r15+rbx+NS_LIVE],0
    je .advance_row
    call ns_rt_key
    cmp rax,[rdi+r11*8]
    jae .advance_row
    mov [rdi+r11*8],rax
.advance_row:
    inc ebx
    test ebx,(1 << NS_BLOCK_SHIFT)-1
    jnz .row
.parent:
    mov ecx,r11d
    xor ecx,1
    mov rax,[rdi+r11*8]
    mov rdx,[rdi+rcx*8]
    cmp rax,rdx
    cmova rax,rdx
    shr r11d,1
    cmp [rdi+r11*8],rax
    je .pending
    mov [rdi+r11*8],rax
    cmp r11d,1
    ja .parent
    jmp .pending
.root:
    mov rax,[rdi+8]
    mov [rdi],rax
    jmp .clean
.clean:
    mov byte [r15+rsi+NS_DIRTY],0
.answer:
    pop rax
    mov ecx,esi
    shl ecx,12
    add ecx,eax
    mov eax,[r15+rcx*8+NS_BEST]
    ret
; ecx = count, esi = query, edx = proven in-range mask. Issue four
; independent answer loads before formatting any result. A dirty table,
; an RNG boundary or a short tail goes through the ordered scalar path.
ns_rt_batch:
    sub rsp,32
    mov [rsp],ecx
    mov [rsp+4],esi
    mov [rsp+8],edx
.loop:
    mov esi,[rsp+4]
    cmp dword [rsp],0
    je .done
    cmp dword [rsp],4
    jb .scalar
    cmp r14d,620
    ja .scalar
    cmp byte [r15+rsi+NS_DIRTY],0
    jne .scalar
    shl esi,15
    lea rdi,[r15+rsi+NS_BEST]
%assign lane 0
%rep 4
    mov eax,[r15+r14*4+NS_TEMPERED+lane*4]
    and eax,[rsp+8]
    mov eax,[rdi+rax*8]
    mov [rsp+16+lane*4],eax
%assign lane lane+1
%endrep
    add r14d,4
%assign lane 0
%rep 4
    mov eax,[rsp+16+lane*4]
    call r13
%assign lane lane+1
%endrep
%undef lane
    sub dword [rsp],4
    jmp .loop
.scalar:
    cmp r14d,624
    jb .ready
    call ns_rt_refill
.ready:
    mov eax,[r15+r14*4+NS_TEMPERED]
    inc r14d
    and eax,[rsp+8]
    call ns_rt_get
    call r13
    dec dword [rsp]
    jmp .loop
.done:
    add rsp,32
    ret
ns_rt_step:
    inc dword [r15+NS_STEPS+rdi*4]
    ret
ns_rt_each:                      ; edi = destination, esi = source
    shl edi,19
    shl esi,19
    lea rdi,[r15+rdi+NS_COL]
    lea rsi,[r15+rsi+NS_COL]
    mov ecx,[r15+NS_COUNT]
    xor edx,edx
%ifndef VOID_DISABLE_VECTOR_EACH
    ; Columns are disjoint or exactly identical. Each lane reads the
    ; original source and destination before a wrapping u32 addition.
    mov eax,ecx
    and eax,-16
    jz .loop
.vector:
%assign k 0
%rep 4
    movdqu xmm0,[rdi+rdx*4+k]
    movdqu xmm1,[rsi+rdx*4+k]
    paddd xmm0,xmm1
    movdqu [rdi+rdx*4+k],xmm0
%assign k k+16
%endrep
%undef k
    add edx,16
    cmp edx,eax
    jb .vector
%endif
.loop:
    cmp edx,ecx
    jae .done
    mov eax,[rsi+rdx*4]
    add [rdi+rdx*4],eax
    inc edx
    jmp .loop
.done:
    ret
; Group membership and tie bounds have been validated at mutation time.
; Bulk updates cannot touch group or tie columns. Fold packed keys directly.
ns_rt_min_range:
    mov rax,-1
    cmp ebx,ecx
    jae .done
.loop:
    cmp byte [r15+rbx+NS_LIVE],0
    je .next
    mov edx,[r15+rbx*4+NS_COL]
.score equ $-4
    xor edx,[rel ns_rt_metadata+20]
    shl rdx,32
    mov r8d,[r15+rbx*4+NS_COL]
.tie equ $-4
    or rdx,r8
    cmp rax,rdx
    cmova rax,rdx
.next:
    inc ebx
    cmp ebx,ecx
    jb .loop
.done:
    ret
; One dense group with tie = slot + eax, checked by the compiler.
ns_rt_shifted_keys:
    mov [r15+JT_BIAS],eax
    mov [r15+NS_COUNT],ebx
    mov [r15+JT_LIVE],ebx
    mov byte [r15+NS_DIRTY],2
    cmp byte [rel ns_virtual_tie],2
    jne .live
    add eax,[rel ns_override_slot]
    mov [r15+NS_OVERRIDE],eax
    ret
.live:
    mov ecx,ebx
    lea rdi,[r15+NS_LIVE]
    mov eax,1
    rep stosb
    ret
; ebx = initial row count, [r10d,r11d) = sufficient range of keys.
; Tie is exactly the slot. Zero-filled JT_BIAS and JT_OTHER are valid.
ns_rt_initial_keys:
    cmp byte [rel ns_rt_drift.cache_flag],3
    jne .ordinary
    xor eax,eax
    jmp ns_rt_shifted_keys
.ordinary:
    mov [r15+NS_COUNT],ebx
    mov [r15+JT_LIVE],ebx
    test byte [rel ns_rt_metadata+NS_PLAN],1
    jz .live
    mov [r15+NS_CHANGES],ebx
.live:
    mov ecx,ebx
    lea rdi,[r15+NS_LIVE]
    mov eax,1
    rep stosb
    mov ebx,r10d
    xor esi,esi
.loop:
    call ns_rt_key
    cmp rax,[r10]
    jae .next
    mov [r10],rax
.next:
    inc ebx
    cmp ebx,r11d
    jb .loop
    ret

ns_rt_fail:
    jmp r12
%include "compiler/state/native_stream.inc"
%include "compiler/state/native_scatter_runtime.inc"
%include "compiler/state/native_group.inc"
%include "compiler/state/native_tune.inc"
%include "compiler/state/native_drift.inc"
ns_rt_end:
