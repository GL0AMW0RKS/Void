; Installed only for one unpinned query with 2..64 groups. r10 points to
; the group's answer, rax contains the validated packed key. Keep both.
ns_group_enabled: db 0
ns_group_touch_stride:
    mov ecx,ebx
    shr ecx,GM_CHUNK_SHIFT
    bts [r15+rdx*8+GM_TOUCH],rcx
    ret

ns_group_remove:
    cmp dword [r15+GM_READY],2
    jb .done
    lea rcx,[r15+NS_BEST]
    mov rdx,r10
    sub rdx,rcx
    shr edx,3
    cmp [r10],rax
    jne .clear
    bts [r15+GM_DIRTY],rdx
.clear:
    cmp dword [r15+GM_READY],GM_STRIDE
    je ns_group_touch_stride
    bt [r15+GM_ORDER],rdx
    jnc .touch
    cmp ebx,[r15+rdx*4+GM_HEAD]
    jne .drop
    cmp ebx,[r15+rdx*4+GM_LAST]
    je .drop
    mov ecx,[r15+rdx*4+GM_STEP]
    add ecx,ebx
    cmp dword [r15+GM_READY],4
    jne .linear
    and ecx,[r15+GM_WRAP]
.linear:
    mov [r15+rdx*4+GM_HEAD],ecx
    jmp .touch
.drop:
    btr [r15+GM_ORDER],rdx
.touch:
    cmp dword [r15+GM_READY],3
    jae .done
    mov ecx,ebx
    shr ecx,GM_CHUNK_SHIFT
    bts [r15+rdx*8+GM_TOUCH],rcx
    shl edx,GM_SHIFT
    btr [r15+rdx+GM_BITS],rbx
.done:
    ret
ns_group_add:
    cmp dword [r15+GM_READY],2
    jb .done
    lea rcx,[r15+NS_BEST]
    mov rdx,r10
    sub rdx,rcx
    shr edx,3
    cmp dword [r15+GM_READY],GM_STRIDE
    jne .ordered
    mov ecx,[rel ns_rt_metadata+24]
    dec ecx
    and ecx,ebx
    cmp ecx,edx
    je ns_group_touch_stride
    ; No bitmap pages exist yet. Reconstruct from live columns on the
    ; next dirty read, after this update and any intervening mutations.
    mov dword [r15+GM_READY],GM_REBUILD
    ret
.ordered:
    ; New members outside the certified suffix cannot outrank it.
    bt [r15+GM_ORDER],rdx
    jnc .insert
    cmp dword [r15+GM_READY],4
    je .limit
    cmp ebx,[r15+rdx*4+GM_HEAD]
    jae .drop
.limit:
    cmp rax,[r15+rdx*8+GM_LIMIT]
    jae .insert
.drop:
    btr [r15+GM_ORDER],rdx
.insert:
    cmp dword [r15+GM_READY],3
    jae .done
    mov ecx,ebx
    shr ecx,GM_CHUNK_SHIFT
    bts [r15+rdx*8+GM_TOUCH],rcx
    shl edx,GM_SHIFT
    bts [r15+rdx+GM_BITS],rbx
.done:
    ret

; ebx=N, r8d=C, r9d=verified inverse. Use only O(G) key calculations.
; Steps follow score order. For max the last key is the smallest score.
ns_group_initial_cycle:
    mov [r15+NS_COUNT],ebx
    mov [r15+JT_LIVE],ebx
    mov ecx,ebx
    lea rdi,[r15+NS_LIVE]
    mov eax,1
    rep stosb
    mov r11d,[rel ns_rt_metadata+24]
    lea eax,[rbx-1]
    mov [r15+GM_WRAP],eax
    sub ebx,r11d                 ; maximum score minus minimum score
    mov r10d,r9d
    imul r10d,r11d
    cmp dword [rel ns_rt_metadata+20],0
    je .forward
    neg r10d
.forward:
    and r10d,[r15+GM_WRAP]
    xor edx,edx
.lane:
    lea ecx,[r11-1]
    mov eax,edx
    imul eax,r8d
    and eax,ecx
    lea esi,[rax+rbx]
    cmp dword [rel ns_rt_metadata+20],0
    je .publish
    xchg eax,esi
.publish:
    mov [r15+rdx*4+GM_STEP],r10d
    mov ecx,eax
    imul ecx,r9d
    and ecx,[r15+GM_WRAP]
    mov [r15+rdx*4+GM_HEAD],ecx
    mov [r15+rdx*8+NS_BEST],ecx
    xor eax,[rel ns_rt_metadata+20]
    mov [r15+rdx*8+NS_BEST+4],eax
    mov ecx,esi
    imul ecx,r9d
    and ecx,[r15+GM_WRAP]
    mov [r15+rdx*4+GM_LAST],ecx
    mov [r15+rdx*8+GM_LIMIT],ecx
    xor esi,[rel ns_rt_metadata+20]
    mov [r15+rdx*8+GM_LIMIT+4],esi
    inc edx
    cmp edx,r11d
    jb .lane
    mov ecx,64
    sub ecx,r11d
    mov rax,-1
    shr rax,cl
    mov [r15+GM_ORDER],rax
    mov [r15+GM_TRIED],rax
    mov dword [r15+GM_READY],4
    ret

; The compiler has verified score = tie = slot and group = slot % G.
; G is a power of two. Last = N-1 - ((N-1-g) & (G-1)).
ns_group_initial_order:
    mov r11d,[rel ns_rt_metadata+24]
    lea r8d,[r11-1]
    mov ebx,[r15+NS_COUNT]
    dec ebx
    xor edx,edx
.lane:
    mov [r15+rdx*4+GM_HEAD],edx
    mov [r15+rdx*4+GM_STEP],r11d
    mov ecx,ebx
    sub ecx,edx
    and ecx,r8d
    mov eax,ebx
    sub eax,ecx
    mov [r15+rdx*4+GM_LAST],eax
    mov ecx,eax
    shl rax,32
    or rax,rcx
    mov [r15+rdx*8+GM_LIMIT],rax
    inc edx
    cmp edx,r11d
    jb .lane
    mov ecx,64
    sub ecx,r11d
    mov rax,-1
    shr rax,cl
    mov [r15+GM_ORDER],rax
    mov [r15+GM_TRIED],rax
    mov dword [r15+GM_READY],3
    ret

; Before allocating bitmap pages, try a dense interleaving. Every slot
; must be live, group(slot) = slot mod bound, and each lane must be a
; rotation of sorted packed keys. CF on failure: caller resets all roots.
; Publish the mask only after checking every lane. No mutation during scan.
ns_group_dense:
    mov ecx,[r15+NS_COUNT]
    cmp ecx,[r15+JT_LIVE]
    jne .fail
    mov eax,[rel ns_rt_metadata+8]
    shl eax,19
    lea r8,[r15+rax+NS_COL]
    mov r11d,[rel ns_rt_metadata+24]
    mov edi,[rel ns_rt_min_range.score]
    add rdi,r15
    mov r9d,[rel ns_rt_min_range.tie]
    add r9,r15
    xor edx,edx
.lane:
    mov ebx,edx
    mov [r15+rdx*4+GM_STEP],r11d
    mov [r15+rdx*4+GM_HEAD],edx
    xor r10d,r10d
.slot:
    cmp [r8+rbx*4],edx
    jne .fail
    mov eax,[rdi+rbx*4]
    xor eax,[rel ns_rt_metadata+20]
    shl rax,32
    mov ecx,[r9+rbx*4]
    or rax,rcx
    cmp ebx,edx
    je .first
    cmp rax,r10
    jae .next
    cmp [r15+rdx*4+GM_HEAD],edx
    jne .fail
    mov [r15+rdx*4+GM_HEAD],ebx
    jmp .root
.first:
    mov [r15+rdx*8+GM_LIMIT],rax
.root:
    mov [r15+rdx*8+NS_BEST],rax
.next:
    mov r10,rax
    add ebx,r11d
    cmp ebx,[r15+NS_COUNT]
    jb .slot
    cmp [r15+rdx*4+GM_HEAD],edx
    je .sorted
    cmp r10,[r15+rdx*8+GM_LIMIT]
    ja .fail
.sorted:
    sub ebx,r11d
    mov [r15+rdx*4+GM_LAST],ebx
    mov [r15+rdx*8+GM_LIMIT],r10
    inc edx
    cmp edx,r11d
    jb .lane
    mov ecx,64
    sub ecx,r11d
    mov rax,-1
    shr rax,cl
    mov [r15+GM_ORDER],rax
    mov [r15+GM_TRIED],rax
    mov dword [r15+GM_READY],3
    clc
    ret
.fail:
    stc
    ret

; A dense but unsorted table may have a constant cyclic stride in key
; order. Infer it from the two lowest packed keys, then verify every key.
; For power-of-two N and G, gcd(stride,N)=G proves full lane coverage.
; The first pass also verifies the group of every physical slot.
ns_group_cyclic:
    mov ecx,[r15+NS_COUNT]
    cmp ecx,[r15+JT_LIVE]
    jne .fail
    lea eax,[rcx-1]
    test eax,ecx
    jnz .fail
    mov [r15+GM_WRAP],eax
    mov r11d,[rel ns_rt_metadata+24]
    lea eax,[r11-1]
    test eax,r11d
    jnz .fail
    mov eax,[rel ns_rt_metadata+8]
    shl eax,19
    lea r8,[r15+rax+NS_COL]
    xor edx,edx
.lane:
    mov ebx,edx
    mov r10,-1
    mov r9,-1
    xor edi,edi
.find:
    cmp [r8+rbx*4],edx
    jne .fail
    call ns_group_slot_key
    cmp rax,r9
    jae .advance
    mov r9,rax
    mov edi,ebx
    cmp rax,r10
    jae .advance
    mov r9,r10
    mov r10,rax
    mov edi,[r15+rdx*4+GM_HEAD]
    mov [r15+rdx*4+GM_HEAD],ebx
.advance:
    add ebx,r11d
    cmp ebx,ecx
    jb .find
    mov ebx,[r15+rdx*4+GM_HEAD]
    sub edi,ebx
    and edi,[r15+GM_WRAP]
    test edi,r11d
    jz .fail
    mov [r15+rdx*4+GM_STEP],edi
    mov [r15+rdx*8+NS_BEST],r10
.verify:
    mov [r15+rdx*4+GM_LAST],ebx
    add ebx,edi
    and ebx,[r15+GM_WRAP]
    cmp ebx,[r15+rdx*4+GM_HEAD]
    je .certified
    call ns_group_slot_key
    cmp rax,r10
    jb .fail
    mov r10,rax
    jmp .verify
.certified:
    mov [r15+rdx*8+GM_LIMIT],r10
    inc edx
    cmp edx,r11d
    jb .lane
    mov ecx,64
    sub ecx,r11d
    mov rax,-1
    shr rax,cl
    mov [r15+GM_ORDER],rax
    mov [r15+GM_TRIED],rax
    mov dword [r15+GM_READY],4
    clc
    ret
.fail:
    stc
    ret

ns_group_build:
    mov eax,[rel ns_rt_metadata+8]
    shl eax,19
    lea r8,[r15+rax+NS_COL]
    xor ebx,ebx
.loop:
    cmp byte [r15+rbx+NS_LIVE],0
    je .next
    mov edx,[r8+rbx*4]
    shl edx,GM_SHIFT
    bts [r15+rdx+GM_BITS],rbx
.next:
    inc ebx
    cmp ebx,[r15+NS_COUNT]
    jb .loop
    ret

; Verify an arithmetic progression of slots in bitmap order. Accept a
; single rotation of sorted packed keys if the prefix minimum is >=
; the suffix maximum. Only the suffix is consumed, never wrap blindly.
; edx = group. A failed attempt has no effect on cached chunk summaries.
ns_group_try_order:
    mov eax,edx
    shl eax,GM_SHIFT
    lea r8,[r15+rax+GM_BITS]
    xor edi,edi                  ; word base
    mov ebx,-1                   ; previous slot
    xor r11d,r11d                ; stride
    xor ecx,ecx                  ; descent count
    mov rsi,-1                   ; prefix minimum
.word:
    mov r9,[r8]
    add r8,8
    test r9,r9
    jz .next
.bit:
    bsf rax,r9
    btr r9,rax
    add eax,edi
    cmp ebx,-1
    je .first
    sub eax,ebx
    test r11d,r11d
    cmovz r11d,eax
    cmp eax,r11d
    jne .done
    add ebx,eax
    call ns_group_slot_key
    cmp rax,r10
    jae .record
    inc ecx
    cmp ecx,1
    jne .done
    mov [r15+rdx*4+GM_HEAD],ebx
    jmp .record
.first:
    mov ebx,eax
    mov [r15+rdx*4+GM_HEAD],ebx
    call ns_group_slot_key
    mov rsi,rax
.record:
    mov r10,rax
    test r9,r9
    jnz .bit
.next:
    add edi,64
    cmp edi,[r15+NS_COUNT]
    jb .word
    test r11d,r11d
    jz .done
    test ecx,ecx
    jz .valid
    cmp rsi,r10
    jb .done
.valid:
    mov [r15+rdx*4+GM_LAST],ebx
    mov [r15+rdx*4+GM_STEP],r11d
    mov [r15+rdx*8+GM_LIMIT],r10
    bts [r15+GM_ORDER],rdx
.done:
    ret
ns_group_slot_key:
    mov eax,[rel ns_rt_min_range.score]
    add rax,r15
    mov eax,[rax+rbx*4]
    xor eax,[rel ns_rt_metadata+20]
    shl rax,32
    push rcx
    mov ecx,[rel ns_rt_min_range.tie]
    add rcx,r15
    mov ecx,[rcx+rbx*4]
    or rax,rcx
    pop rcx
    ret

; Repeated repairs amortize a second level of summaries. Keep each
; group's first build lazy. Later growth touches every newly used chunk.
ns_group_repair:
    mov ecx,[r15+NS_COUNT]
%ifdef VOID_DISABLE_GROUP_CHUNKS
    jmp .whole
%endif
    cmp dword [r15+GM_READY],GM_STRIDE
    je .unordered_stride
    cmp dword [r15+GM_REPAIRS],128
    jb .whole
%ifndef VOID_DISABLE_GROUP_ORDER
    mov edx,[r15+GM_CURRENT]
    bts [r15+GM_TRIED],rdx
    jc .checked
    push rsi
    call ns_group_try_order
    pop rsi
    mov ecx,[r15+NS_COUNT]
.checked:
    bt [r15+GM_ORDER],rdx
    jnc .unordered
    mov ebx,[r15+rdx*4+GM_HEAD]
    jmp ns_group_slot_key
.unordered:
%endif
.unordered_stride:
    cmp ecx,4096
    jb .whole
    mov eax,[r15+GM_CURRENT]
    bts [r15+GM_INDEXED],rax
    jc .reuse
    mov edi,eax
    shl edi,9
    lea rdi,[r15+rdi+GM_SUMMARY]
    mov rax,-1
    mov ecx,64
    rep stosq
    mov eax,[r15+GM_CURRENT]
    mov ecx,[r15+NS_COUNT]
    dec ecx
    shr ecx,GM_CHUNK_SHIFT
    mov rdi,-2
    shl rdi,cl
    not rdi
    jmp .begin
.reuse:
    mov rdi,[r15+rax*8+GM_TOUCH]
.begin:
    mov qword [r15+rax*8+GM_TOUCH],0
.loop:
    test rdi,rdi
    jz .reduce
    bsf rcx,rdi
    btr rdi,rcx
    shl ecx,GM_CHUNK_SHIFT
    mov [r15+GM_FIRST],ecx
    add ecx,1 << GM_CHUNK_SHIFT
    cmp ecx,[r15+NS_COUNT]
    cmova ecx,[r15+NS_COUNT]
    mov [r15+GM_END],ecx
    push rdi
    call ns_group_query
    pop rdi
    mov edx,[r15+GM_CURRENT]
    shl edx,6
    mov ecx,[r15+GM_FIRST]
    shr ecx,GM_CHUNK_SHIFT
    add edx,ecx
    mov [r15+rdx*8+GM_SUMMARY],rax
    jmp .loop
.reduce:
    mov edx,[r15+GM_CURRENT]
    shl edx,9
    lea rdi,[r15+rdx+GM_SUMMARY]
    mov ecx,[r15+NS_COUNT]
    dec ecx
    shr ecx,GM_CHUNK_SHIFT
    mov rax,[rdi+rcx*8]
.next:
    dec ecx
    js .done
    cmp rax,[rdi+rcx*8]
    cmova rax,[rdi+rcx*8]
    jmp .next
.done:
    ret
.whole:
    mov dword [r15+GM_FIRST],0
    mov [r15+GM_END],ecx
    jmp ns_group_query

; Bitmap walk. Bits above the high-water mark have never been set.
; Offset, group and direction are inferred from the checked schema.
; Iterate only the known lane, including holes and a partial last chunk.
; Later changes to ties and priorities are read from the current columns.
ns_group_stride:
    mov ebx,[r15+GM_FIRST]
    add ebx,[r15+GM_CURRENT]
    mov ecx,[r15+GM_END]
    mov edx,[rel ns_rt_metadata+24]
    mov r8d,[rel ns_rt_min_range.score]
    add r8,r15
    mov r9d,[rel ns_rt_min_range.tie]
    add r9,r15
    mov r10d,[rel ns_rt_metadata+20]
    mov rax,-1
    cmp ebx,ecx
    jae .done
.loop:
    cmp byte [r15+rbx+NS_LIVE],0
    je .next
    mov r11d,[r8+rbx*4]
    xor r11d,r10d
    shl r11,32
    mov edi,[r9+rbx*4]
    or r11,rdi
    cmp rax,r11
    cmova rax,r11
.next:
    add ebx,edx
    cmp ebx,ecx
    jb .loop
.done:
    ret

ns_group_query:
    cmp dword [r15+GM_READY],GM_STRIDE
    je ns_group_stride
    cmp byte [r15+JT_OS],0
    je ns_group_reference
    cmp dword [r15+JT_STATE],0
    jl ns_group_reference
    jg ns_tune_range.ready
    inc dword [r15+JT_HOT]
    cmp dword [r15+JT_HOT],64
    jb ns_group_reference
    push rsi
    call ns_tune_build
    pop rsi
    jmp ns_group_query

ns_group_reference:
    mov eax,[r15+GM_CURRENT]
    shl eax,GM_SHIFT
    lea r8,[r15+rax+GM_BITS]
    mov rax,-1
    mov ebx,[r15+GM_FIRST]
    mov ecx,ebx
    shr ecx,3
    add r8,rcx
.word:
    mov r9,[r8]
    add r8,8
    test r9,r9
    jz .next
.bit:
    bsf rcx,r9
    btr r9,rcx
    add ecx,ebx
    mov edx,[rel ns_rt_min_range.score]
    lea rdx,[r15+rdx]
    mov edx,[rdx+rcx*4]
    xor edx,[rel ns_rt_metadata+20]
    shl rdx,32
    mov r11d,[rel ns_rt_min_range.tie]
    add r11,r15
    mov ecx,[r11+rcx*4]
    or rdx,rcx
    cmp rax,rdx
    cmova rax,rdx
    test r9,r9
    jnz .bit
.next:
    add ebx,64
    cmp ebx,[r15+GM_END]
    jb .word
    ret

; Same read-only sampling contract as the dense kernels. r10 holds
; the starting timestamp; rdi and rsi hold the sampler's loop state.
; Test different bit extraction and tie-loading strategies.
%macro gm_kernel 1
gm_start%1:
    mov eax,[r15+GM_CURRENT]
    shl eax,GM_SHIFT
    lea r8,[r15+rax+GM_BITS]
    mov rax,-1
    mov ebx,[r15+GM_FIRST]
    mov ecx,ebx
    shr ecx,3
    add r8,rcx
%%word:
    mov r9,[r8]
    add r8,8
    test r9,r9
    jz %%next
%%bit:
    bsf rcx,r9
%if %1 = 1
    btr r9,rcx
%else
    lea rdx,[r9-1]
    and r9,rdx
%endif
    add ecx,ebx
    mov edx,[r15+rcx*4+NS_COL]
gm_score%1 equ $-4
    xor edx,strict dword 0
gm_direction%1 equ $-4
%if %1 = 3
    mov r11,rax
    shr r11,32
    cmp edx,r11d
    ja %%skip
%endif
    shl rdx,32
    mov ecx,[r15+rcx*4+NS_COL]
gm_tie%1 equ $-4
    or rdx,rcx
    cmp rax,rdx
%if %1 = 2
    jbe %%skip
    mov rax,rdx
%else
    cmova rax,rdx
%endif
%%skip:
    test r9,r9
    jnz %%bit
%%next:
    add ebx,64
    cmp ebx,[r15+GM_END]
    jb %%word
    ret
%endmacro
gm_kernel 1
gm_kernel 2
gm_kernel 3
gm_end:
%unmacro gm_kernel 1
%if gm_end-gm_start1 > 4096
    %error Group kernels exceed one code page
%endif

ns_group_emit:
    mov rdx,rdi
    lea rsi,[rel gm_start1]
    mov ecx,gm_end-gm_start1
    rep movsb
%assign g 1
%rep 3
    lea rax,[rdx+gm_start%+g-gm_start1]
    mov [r15+JT_PTR+8*g],rax
    mov eax,[rel ns_rt_min_range.score]
    mov [rdx+gm_score%+g-gm_start1],eax
    mov eax,[rel ns_rt_min_range.tie]
    mov [rdx+gm_tie%+g-gm_start1],eax
    mov eax,[rel ns_rt_metadata+20]
    mov [rdx+gm_direction%+g-gm_start1],eax
%assign g g+1
%endrep
%undef g
    ret
