; Runtime code generation for a full, dense block in a single-group query.
; The compiler emits this builder into the program. No pointers or code
; bytes come from the input. The block length and lane counts divide exactly.
%if NS_BLOCK_SHIFT != 7
    %error Recheck JIT loop bounds for the new block size
%endif
; A whole scan can use the same trained reduction. Consume only complete
; blocks and keep the original bounds on the last partial block.
ns_tune_all:
    cmp byte [r15+JT_OS],0
    je ns_rt_min_range
    cmp ecx,128
    jb ns_rt_min_range
    mov rdi,-1
.loop:
    push rbx
    lea ecx,[rbx+128]
    call ns_tune_range
    pop rbx
    cmp rdi,rax
    cmova rdi,rax
    add ebx,128
    mov ecx,[r15+NS_COUNT]
    lea eax,[rbx+128]
    cmp eax,ecx
    ja .tail
%ifndef VOID_DISABLE_SCAN_SPAN
    ; The preceding block checked the family and the score/tie columns
    ; are read-only throughout this scan. Combine the remaining complete
    ; dense blocks, but never consume the next sampling window.
    cmp ecx,[r15+JT_LIVE]
    jne .loop
    cmp dword [r15+JT_STATE],0
    jle .loop
%ifdef VOID_DISABLE_SHAPE_CACHE
    ; In the single-family control a failed affine guard takes the
    ; reference path, so a cached winner can still be inadmissible.
    cmp dword [r15+JT_STATE],2
    jne .valid
    cmp dword [r15+JT_OTHER],0
    jne .loop
    mov eax,[r15+JT_BIAS]
    add eax,ecx
    jc .loop
.valid:
%endif
    cmp dword [r15+JT_RUNS],12
    jb .loop
    sub ecx,ebx
    shr ecx,7
    cmp ecx,[r15+JT_LEFT]
    cmova ecx,[r15+JT_LEFT]
    test ecx,ecx
    jz .loop
    sub [r15+JT_LEFT],ecx
    shl ecx,7
    add ecx,ebx
    push rcx
    call ns_tune_range.dispatch
    pop rbx
    cmp rdi,rax
    cmova rdi,rax
    mov ecx,[r15+NS_COUNT]
    lea eax,[rbx+128]
    cmp eax,ecx
%endif
    jbe .loop
.tail:
    call ns_rt_min_range
    cmp rax,rdi
    cmova rax,rdi
    ret

ns_tune_range:
    cmp byte [r15+JT_OS],0
    je ns_rt_min_range
    mov eax,[r15+NS_COUNT]
    cmp eax,ecx
    jb .miss
    cmp eax,[r15+JT_LIVE]
    je .dense
    ; A deletion elsewhere does not invalidate a dense block. NS_LIVE
    ; stores 0/1 bytes. Fold all 128 bytes before bypassing live checks.
    movdqu xmm0,[r15+rbx+NS_LIVE]
%assign offset 16
%rep 7
    movdqu xmm1,[r15+rbx+NS_LIVE+offset]
    pand xmm0,xmm1
%assign offset offset+16
%endrep
%undef offset
    pxor xmm1,xmm1
    pcmpeqb xmm0,xmm1
    pmovmskb edx,xmm0
    test edx,edx
    jnz .miss
.dense:
    mov edx,[r15+JT_STATE]
    test edx,edx
    js ns_rt_min_range
    jz .cold
%ifndef VOID_DISABLE_SHAPE_CACHE
    ; Bias is frozen once either family has been published. Only use the
    ; affine family when all live ties agree AND no index can wrap.
    cmp dword [r15+JT_OTHER],0
    jne .packed
    add eax,[r15+JT_BIAS]
    jc .packed
    cmp edx,2
    je .ready
    jmp .switch
.packed:
    cmp edx,1
    je .ready
.switch:
    call ns_swap_family
%else
    cmp edx,2
    jne .ready
    cmp dword [r15+JT_OTHER],0
    jne .miss
    add eax,[r15+JT_BIAS]
    jc .miss
%endif
.ready:
    cmp dword [r15+JT_RUNS],12
    jb ns_tune_sample
    sub dword [r15+JT_LEFT],1
    jc .resample
.dispatch:
    inc dword [r15+JT_HITS]
    mov eax,[r15+JT_WINNER]
    test eax,eax
    jnz .generated
    jmp [r15+JT_PTR]
.generated:
    inc dword [r15+JT_GENERATED]
    jmp [r15+JT_PTR+rax*8]
.miss:
    inc dword [r15+JT_MISSES]
    jmp ns_rt_min_range
.cold:
    inc dword [r15+JT_HOT]
    cmp dword [r15+JT_HOT],64
    jb ns_rt_min_range
    push rbx
    push rcx
    push rsi
    push rdi
    push r11
    call ns_tune_build
    pop r11
    pop rdi
    pop rsi
    pop rcx
    pop rbx
    jmp ns_tune_range
.resample:
    mov dword [r15+JT_RUNS],0
    pxor xmm0,xmm0
    movdqu [r15+JT_COST],xmm0
    movdqu [r15+JT_COST+16],xmm0

; Four candidates on identical read-only input, rotating the first one.
; Each call consumes ebx,ecx. Keep the start index and oracle on stack.
ns_tune_sample:
    push rdi
    push rsi
    push r11
    push rbx
    call [r15+JT_PTR]
    push rax
    mov esi,[r15+JT_RUNS]
    mov edi,4
.probe:
    and esi,3
    mov ebx,[rsp+8]
    lea ecx,[rbx+128]
    lfence
    rdtsc
    lfence
    mov r10d,eax
    call [r15+JT_PTR+rsi*8]
    mov r9,rax
    lfence
    rdtsc
    lfence
    sub eax,r10d
    cmp r9,[rsp]
    jne .reject
    add [r15+JT_COST+rsi*8],rax
    inc esi
    dec edi
    jnz .probe
    inc dword [r15+JT_RUNS]
    cmp dword [r15+JT_RUNS],12
    jne .result
    mov dword [r15+JT_LEFT],1024
    inc dword [r15+JT_ROUNDS]
    xor ecx,ecx
    mov eax,1
.choose:
    mov rdx,[r15+JT_COST+rax*8]
    cmp rdx,[r15+JT_COST+rcx*8]
    cmovb ecx,eax
    inc eax
    cmp eax,4
    jb .choose
%ifdef VOID_TEST_VECTOR
    ; Deterministic differential tests after all four candidates matched.
    cmp dword [r15+JT_VECTOR],1
    jne .selected
    mov ecx,3
.selected:
%endif
%ifndef VOID_DISABLE_STABLE_HORIZON
    ; Repeated large flat scans can exhaust 1024 blocks in one query.
    ; On consecutive wins of the vector kernel extend only this family's
    ; lease. A changed shape still switches immediately.
    cmp ecx,3
    jne .publish
    cmp [r15+JT_WINNER],ecx
    jne .publish
    cmp dword [r15+JT_VECTOR],1
    jne .publish
    cmp dword [r15+NS_ACTIVE],0
    jne .publish
    cmp dword [r15+NS_COUNT],8192
    jb .publish
    mov dword [r15+JT_LEFT],8192
.publish:
%endif
    mov [r15+JT_WINNER],ecx
    jmp .result
.reject:
    inc dword [r15+JT_REJECT]
    mov dword [r15+JT_STATE],-1
.result:
    pop rax
    pop rbx
    pop r11
    pop rsi
    pop rdi
    ret

; Allocate one private RW page, seal RX before publishing. Darwin and
; Linux have distinct syscall numbers, flags and failure conventions.
ns_tune_build:
    mov dword [r15+JT_STATE],-1
    mov eax,9
    mov r10d,0x22
    cmp byte [r15+JT_OS],3
    je .map
    mov eax,0x20000c5
    mov r10d,0x1002
.map:
    xor edi,edi
    mov esi,4096
    mov edx,3
    mov r8,-1
    xor r9d,r9d
    syscall
    jc .done
    test rax,rax
    jle .done
    mov rdi,rax
    mov [r15+JT_PTR+8],rax
    cmp byte [rel ns_group_enabled],0
    je .dense
    lea rax,[rel ns_group_reference]
    mov [r15+JT_PTR],rax
    call ns_group_emit
    mov r11d,3
    jmp .protect
.dense:
    lea rax,[rel ns_rt_min_range]
    mov [r15+JT_PTR],rax
    mov r11d,1
    cmp dword [r15+JT_OTHER],0
    jne .packed
    mov eax,[r15+JT_BIAS]
    add eax,[r15+NS_COUNT]
    jc .packed
    inc r11d
.packed:
    ; Both families live in the same mapping. Keep the first entry at
    ; the page base for the protection change and failure cleanup.
    call .family
%ifndef VOID_DISABLE_SHAPE_CACHE
    ; The enclosing answer table starts at UINT64_MAX, not zero.
    push rdi
    lea rdi,[r15+JT_ALT]
    xor eax,eax
    mov ecx,JT_SIZE/8
    rep stosq
    pop rdi
    push r11
    xor r11d,3
    mov rax,[r15+JT_PTR]
    mov [r15+JT_PTR+JT_DELTA],rax
    mov [r15+JT_PTR+8+JT_DELTA],rdi
    call .alternate
    pop r11
%endif
    jmp .protect
%macro jt_family 2
%1:
    mov r9d,1
    call ns_tune_emit
    mov [r15+JT_PTR+16+%2],rdi
    mov r9d,4
    call ns_tune_emit
    mov [r15+JT_PTR+24+%2],rdi
%ifdef VOID_DISABLE_PACKED_VECTOR
    cmp r11d,2
    jne %%scalar
%endif
    mov eax,1
    cpuid
    bt ecx,19
    jnc %%scalar
    mov dword [r15+JT_VECTOR+%2],1
    jmp ns_tune_emit_vector
%%scalar:
    mov r9d,8
    jmp ns_tune_emit
%endmacro
    jt_family .family,0
%ifndef VOID_DISABLE_SHAPE_CACHE
    jt_family .alternate,JT_DELTA
%endif
%unmacro jt_family 2
.protect:
    mov rdi,[r15+JT_PTR+8]
    mov esi,4096
    mov edx,5
    mov eax,10
    cmp byte [r15+JT_OS],3
    je .seal
    mov eax,0x200004a
.seal:
    push r11
    syscall
    pop r11
    jc .discard
    test rax,rax
    jnz .discard
    mov [r15+JT_STATE],r11d
.done:
    ret
.discard:
    mov eax,11
    cmp byte [r15+JT_OS],3
    je .free
    mov eax,0x2000049
.free:
    mov rdi,[r15+JT_PTR+8]
    mov qword [r15+JT_PTR+8],0  ; released here, never again by an object caller
    mov esi,4096
    syscall
    ret

; Emit straight-line lanes using bounded displacement patches. Affine
; ties increase with the index, so strict score improvement keeps the
; earliest tie. Other data must compare both halves of the packed key.
%macro jt_copy 2
    lea rsi,[rel %1]
    mov ecx,%2-%1
    rep movsb
%endmacro
ns_tune_emit:
    jt_copy jt_start,jt_load
    mov r10,rdi
    xor ebx,ebx
.lane:
    jt_copy jt_load,jt_invert
    mov eax,[rel ns_rt_min_range.score]
    lea eax,[rax+rbx*4]
    mov [rdi-4],eax
    cmp dword [rel ns_rt_metadata+20],0
    je .key
    jt_copy jt_invert,jt_pair
.key:
    cmp r11d,2
    je .affine
    jt_copy jt_pair,jt_merge
    mov eax,[rel ns_rt_min_range.tie]
    lea eax,[rax+rbx*4]
    mov [rdi-4],eax
    jt_copy jt_merge,jt_select
    cmp r9d,8
    je .branch
    jt_copy jt_select,jt_branch
    jmp .next
.branch:
    jt_copy jt_branch,jt_affine
    jmp .next
.affine:
    cmp r9d,1
    jne .skip
    jt_copy jt_cmov,jt_advance
    mov eax,[r15+JT_BIAS]
    mov [rdi+jt_cmov_disp-jt_advance],eax
    jmp .next
.skip:
    jt_copy jt_affine,jt_cmov
    mov eax,[r15+JT_BIAS]
    add eax,ebx
    mov [rdi-4],eax
.next:
    inc ebx
    cmp ebx,r9d
    jb .lane
    jt_copy jt_advance,jt_finish
    mov [rdi+jt_stride-jt_finish],r9b
    mov rax,r10
    sub rax,rdi
    mov dword [rdi+jt_loop_disp-jt_finish],eax
    cmp r11d,2
    jne .ret
    jt_copy jt_finish,jt_return
.ret:
    mov al,0xc3
    stosb
    ret

jt_start:
    mov rax,-1
jt_load:
    mov edx,[r15+rbx*4+NS_COL]
jt_invert:
    not edx
jt_pair:
    shl rdx,32
    mov r8d,[r15+rbx*4+NS_COL]
jt_merge:
    or rdx,r8
jt_select:
    cmp rax,rdx
    cmova rax,rdx
jt_branch:
    cmp rax,rdx
    jbe jt_affine
    mov rax,rdx
jt_affine:
    cmp rax,rdx
    jbe jt_cmov
    mov rax,rdx
    lea r8d,[rbx+0x12345678]
jt_cmov:
    lea r9d,[rbx+0x12345678]
jt_cmov_disp equ $-4
    cmp rax,rdx
    cmova rax,rdx
    cmova r8d,r9d
jt_advance:
    ; Fixed-width loop template: add ebx,imm8; cmp ebx,ecx; jb rel32.
    db 0x83,0xc3
jt_stride:
    db 1
    db 0x39,0xcb
    db 0x0f,0x82
jt_loop_disp:
    dd 0
jt_finish:
    shl rax,32
    or rax,r8
jt_return:
%if (jt_return-jt_start)*16 > 4096
    %error Generated candidates exceed one page
%endif
; Reduce a nonempty multiple of 128 rows, then resolve the tie using
; the observed family. The caller proves the whole span is live.
; Bind the column displacement, ordering and observed tie offset.
ns_tune_emit_vector:
    mov rdx,rdi
    jt_copy jt_vec,jt_vec_seek
    cmp r11d,2
    jne .packed
    jt_copy jt_vec_seek,jt_vec_end
    mov eax,[r15+JT_BIAS]
    mov [rdx+jt_vec_bias-jt_vec],eax
    jmp .common
.packed:
    jt_copy jt_ties,jt_ties_end
    mov eax,[rel ns_rt_min_range.tie]
    mov [rdx+jt_vec_seek-jt_vec+jt_tie_col-jt_ties],eax
.common:
    mov eax,[rel ns_rt_min_range.score]
    mov [rdx+jt_vec_col-jt_vec],eax
    mov eax,[rel ns_rt_metadata+20]
    mov [rdx+jt_vec_xor-jt_vec],eax
    test eax,eax
    jz .done
    ; PMINUD and PMAXUD have the same register encoding and length.
%assign k 0
%rep 9
    mov byte [rdx+jt_vec_op%+k-jt_vec],0x3f
%assign k k+1
%endrep
%undef k
.done:
    ret

%macro jt_min 3
    pminud %2,%3
jt_vec_op%1 equ $-2
%endmacro
jt_vec:
    sub ecx,ebx
    shl ecx,2
    lea r8,[r15+rbx*4+NS_COL]
jt_vec_col equ $-4
    movdqu xmm0,[r8]
    movdqu xmm1,[r8+16]
    movdqu xmm2,[r8+32]
    movdqu xmm3,[r8+48]
    mov edx,64
jt_vec_fold:
    movdqu xmm4,[r8+rdx]
    jt_min 0,xmm0,xmm4
    movdqu xmm4,[r8+rdx+16]
    jt_min 1,xmm1,xmm4
    movdqu xmm4,[r8+rdx+32]
    jt_min 2,xmm2,xmm4
    movdqu xmm4,[r8+rdx+48]
    jt_min 3,xmm3,xmm4
    add edx,64
    cmp edx,ecx
    jb jt_vec_fold
jt_vec_reduce:
    jt_min 4,xmm0,xmm1
    jt_min 5,xmm2,xmm3
    jt_min 6,xmm0,xmm2
    pshufd xmm1,xmm0,0x4e
    jt_min 7,xmm0,xmm1
    pshufd xmm1,xmm0,0xb1
    jt_min 8,xmm0,xmm1
    movd eax,xmm0
    xor eax,strict dword 0
jt_vec_xor equ $-4
    shl rax,32
    xor edx,edx
jt_vec_seek:
    movdqa xmm5,xmm0
    ; Sixteen comparisons share a branch. Pack all-zero/all-one lanes
    ; into a bitmask in slot order.
.seek:
%macro jt_score_mask 0
%assign n 0
%rep 4
    movdqu xmm%+n,[r8+rdx+n*16]
    pcmpeqd xmm%+n,xmm5
%assign n n+1
%endrep
%undef n
    packssdw xmm0,xmm1
    packssdw xmm2,xmm3
    packsswb xmm0,xmm2
%endmacro
    jt_score_mask
    pmovmskb r9d,xmm0
    test r9d,r9d
    jnz jt_vec_found
    add edx,64
    cmp edx,ecx
    jb .seek
    mov rax,-1
    ret
jt_vec_found:
    bsf r9d,r9d
    shr edx,2
    add edx,r9d
    lea edx,[rbx+rdx+0x12345678]
jt_vec_bias equ $-4
    or rax,rdx
    ret
jt_vec_end:
; For arbitrary ties, find the lowest tie among ALL matching scores.
; Only load tie values for matching scores. Keep r10 intact for the timer.
jt_ties:
    lea r9,[r15+rbx*4+NS_COL]
jt_tie_col equ $-4
    movdqa xmm5,xmm0
%ifndef VOID_DISABLE_OUTLIER
    ; With exactly one exception, the XOR identifies it even after
    ; replacements and deletions. If it cannot win, all matching ties
    ; increase with the slot. No assumption about its location/value.
    cmp dword [r15+JT_OTHER],1
    jne .all
    mov edx,[r15+JT_BIAS]
    add edx,[r15+NS_COUNT]
    jc .all
    mov edx,[r15+JT_OUTLIER]
    sub edx,ebx
    jb .first
    shl edx,2
    cmp edx,ecx
    jae .first
    movd xmm1,[r8+rdx]
    pcmpeqd xmm1,xmm5
    movd edx,xmm1
    test edx,edx
    jnz .all
.first:
    xor edx,edx
.seek:
    jt_score_mask
    pmovmskb ebx,xmm0
    test ebx,ebx
    jnz .found
    add r9,64
    add edx,64
    cmp edx,ecx
    jb .seek
    mov rax,-1
    ret
.found:
    bsf ebx,ebx
    mov edx,[r9+rbx*4]
    or rax,rdx
    ret
.all:
    xor edx,edx
%endif
    push rsi
    push rdi
    mov esi,-1
.scan:
    jt_score_mask
    pmovmskb ebx,xmm0
    test ebx,ebx
    jz .next
.match:
    bsf edi,ebx
    btr ebx,edi
    mov edi,[r9+rdi*4]
    cmp esi,edi
    cmova esi,edi
    test ebx,ebx
    jnz .match
.next:
    add r9,64
    add edx,64
    cmp edx,ecx
    jb .scan
    or rax,rsi
    pop rdi
    pop rsi
    ret
%unmacro jt_score_mask 0
jt_ties_end:
%if (jt_return-jt_start)*26 + 2*(jt_vec_end-jt_vec) + (jt_ties_end-jt_ties) > 4096
    %error Vector tuning candidates exceed one page
%endif
%unmacro jt_min 3
%unmacro jt_copy 2

; Reuse the selected vector kernel's horizontal reduction and exact tie
; logic after computing new scores in place. Only for a flat, dense table.
; The live count and bias guard must hold *before* any store is issued.
ns_rt_each_score:
    cmp dword [r15+NS_ACTIVE],0
    jne .ordinary
    cmp dword [r15+JT_STATE],0
    jle .ordinary
    mov ecx,[r15+NS_COUNT]
    test ecx,ecx
    jz .ordinary
    test ecx,127
    jnz .ordinary
    cmp ecx,[r15+JT_LIVE]
    jne .ordinary
    mov eax,1
    cmp dword [r15+JT_OTHER],0
    jne .shape
    mov edx,[r15+JT_BIAS]
    add edx,ecx
    jc .shape
    inc eax
.shape:
    cmp eax,[r15+JT_STATE]
%ifndef VOID_DISABLE_SHAPE_CACHE
    je .selected
    call ns_swap_family
.selected:
%else
    jne .ordinary
%endif
    cmp dword [r15+JT_VECTOR],1
    jne .ordinary
    cmp dword [r15+JT_WINNER],3
    jne .ordinary
    cmp dword [r15+JT_RUNS],12
    jne .ordinary
    mov edx,ecx
    shr edx,7
    cmp edx,[r15+JT_LEFT]
    ja .ordinary
    sub [r15+JT_LEFT],edx
    inc dword [r15+JT_HITS]
    inc dword [r15+JT_GENERATED]
%ifdef VOID_SHAPE_TRACE
    inc dword [r15+JT_ALT+16]
%endif
    shl edi,19
    shl esi,19
    lea r8,[r15+rdi+NS_COL]
    lea rsi,[r15+rsi+NS_COL]
    shl ecx,2
    xor ebx,ebx
    xor edx,edx
    cmp dword [rel ns_rt_metadata+20],0
    jne .max
    pcmpeqd xmm0,xmm0
%macro jt_update_reduce 1
    movdqa xmm1,xmm0
    movdqa xmm2,xmm0
    movdqa xmm3,xmm0
%%loop:
%assign j 0
%rep 4
    movdqu xmm4,[r8+rdx+j*16]
    movdqu xmm5,[rsi+rdx+j*16]
    paddd xmm4,xmm5
    movdqu [r8+rdx+j*16],xmm4
    %1 xmm%+j,xmm4
%assign j j+1
%endrep
%undef j
    add edx,64
    cmp edx,ecx
    jb %%loop
%endmacro
    jt_update_reduce pminud
    jmp .finish
.max:
    pxor xmm0,xmm0
    jt_update_reduce pmaxud
%unmacro jt_update_reduce 1
.finish:
    mov rax,[r15+JT_PTR+24]
    add rax,jt_vec_reduce-jt_vec
    call rax
    mov [r15+NS_BEST],rax
    mov dword [r15+NS_ORDER],0
    mov dword [r15+NS_CHANGES],0
    mov byte [r15+NS_DIRTY],0
    ret
.ordinary:
    mov byte [r15+NS_DIRTY],2
    jmp ns_rt_each

%ifndef VOID_DISABLE_SHAPE_CACHE
ns_swap_family:
    ; Save partial samples too. Counters for rounds, hits and misses
    ; describe the entire program, independent of the active family.
%macro jt_swap32 1
    mov eax,[r15+%1]
    mov edx,[r15+%1+JT_DELTA]
    mov [r15+%1],edx
    mov [r15+%1+JT_DELTA],eax
%endmacro
    jt_swap32 JT_RUNS
    jt_swap32 JT_WINNER
    jt_swap32 JT_LEFT
    jt_swap32 JT_VECTOR
%unmacro jt_swap32 1
%assign off 0
%rep 4
    movdqu xmm0,[r15+JT_PTR+off]
    movdqu xmm1,[r15+JT_PTR+off+JT_DELTA]
    movdqu [r15+JT_PTR+off],xmm1
    movdqu [r15+JT_PTR+off+JT_DELTA],xmm0
%assign off off+16
%endrep
%undef off
    xor dword [r15+JT_STATE],3
%ifdef VOID_SHAPE_TRACE
    inc dword [r15+JT_ALT+20]
%endif
    ret
%endif
