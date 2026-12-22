; Late representation selection, after collecting every observer and write.
; 0 = ordinary, 1 = reuse coefficients, 2 = defer stores to dump,
; 3 = no score or increment array required, even at dump.
ns_plan_drift:
%ifndef VOID_DISABLE_DRIFT_CACHE
    ; Keep the proof across loops only when every bulk statement was
    ; lowered to a checked progression and no individual write can
    ; change the score or any increment column. Puts invalidate on entry.
    mov ecx,[ns_ndrift]
    test ecx,ecx
    jz .done
    cmp ecx,[ns_nbulk]
    jne .done
    mov eax,[ns_sources]
    mov ecx,[ns_meta+12]
    bts eax,ecx
    test eax,[ns_written]
    jnz .done
    mov byte [ns_blob+ns_rt_drift.cache_flag-ns_rt],1
%ifndef VOID_DISABLE_DELAYED_DRIFT
    ; Every observation is inside a recognized update/query loop. A
    ; single fused population and no deletes fix the live interval. All
    ; loops use one immutable increment column distinct from the score.
    cmp byte [ni_fused],1
    jne .done
    cmp dword [ni_puts],1
    jne .done
    cmp dword [ns_deletes],0
    jne .done
    mov eax,[ns_reads]
    cmp eax,[ns_ndrift]
    jne .done
    mov eax,[ns_sources]
    bt eax,ecx
    jc .done
    lea edx,[rax-1]
    test eax,edx
    jnz .done
    mov byte [ns_blob+ns_rt_drift.cache_flag-ns_rt],2
%ifndef VOID_DISABLE_VIRTUAL_COLUMNS
    call ns_try_virtual
%endif
%endif
%endif
.done:
    ret

; Only after the deferred-write proof. The source cannot alias a key:
; key maintenance still loads the physical group and tie columns.
ns_try_virtual:
    cmp dword [ni_rows],2048
    jb .no
    bsf edx,[ns_sources]
    jz .no
    cmp edx,[ns_meta+8]
    je .no
    cmp edx,[ns_meta+16]
    je .no
    lea r10,[ns_blob+ns_virtual_descriptor-ns_rt]
    mov [r10],edx
    mov eax,[ni_rows]
    mov [r10+4],eax
    mov ecx,[ns_meta+12]
    call .coefficients
    jnc .no
    mov [r10+8],eax
    mov [r10+12],esi
    mov ecx,[r10]
    call .coefficients
    jnc .no
    mov [r10+16],eax
    mov [r10+20],esi
    ; Neither fragment can call, trap, or have an external fixup.
    ; Validate both before touching the emitted population loop.
    call .skip
    mov ecx,[ns_meta+12]
    call .skip
    mov byte [ns_blob+ns_rt_drift.cache_flag-ns_rt],3
    ; A single mutable slot can replace the entire tie column. Require
    ; every point update to be to that key, so no live bitmap is needed.
    mov ecx,[ns_meta+8]
    bt [ns_written],ecx
    jc .no
    mov ecx,[ns_meta+16]
    cmp ecx,[ns_meta+8]
    je .no
%ifdef VOID_EXPERIMENT_VIRTUAL_TIE
    mov byte [ns_blob+ns_virtual_tie-ns_rt],1
%elifndef VOID_DISABLE_SINGLE_OVERRIDE
    mov eax,[ns_written]
    btr eax,ecx
    test eax,eax
    jnz .no
    mov eax,[ns_write_slot]
    cmp eax,-1
    jne .bounded
    xor eax,eax
.bounded:
    cmp eax,[ni_rows]
    jae .no
    mov [ns_blob+ns_override_slot-ns_rt],eax
    mov byte [ns_blob+ns_virtual_tie-ns_rt],2
    ; No index root can be observed during this program.
    mov rdx,[ns_root_count]
    mov dword [rdx],0
%else
    jmp .no
%endif
    call .skip
    ; If no physical initializers remain, replace the whole loop by
    ; ebx=N and resume at publication of the final induction value.
    mov ecx,[ns_meta]
.check:
    dec ecx
    cmp ecx,[ns_meta+16]
    je .next
    cmp ecx,[ns_meta+12]
    je .next
    bt [ns_sources],ecx
    jc .next
    cmp dword [ni_store_size+rcx*4],0
    jne .no
.next:
    test ecx,ecx
    jnz .check
    mov rdx,[ni_store_pos]
    mov byte [rdx],0xbb
    mov eax,[ni_rows]
    mov [rdx+1],eax
    mov byte [rdx+5],0xe9
    mov rax,[ni_loop_end]
    sub rax,rdx
    sub eax,10
    mov [rdx+6],eax
.no:
    clc
    ret
.coefficients:
    mov edx,[ni_store_size+rcx*4]
    test edx,edx
    jz .form
    sub edx,2
    cmp edx,127
    ja .no
.form:
    mov edx,[ni_form+rcx*4]
    xor esi,esi
    mov eax,1
    cmp edx,NS_COUNTER
    je .ok
    mov eax,[ni_factor+rcx*4]
    cmp edx,NS_SCALED
    je .ok
    mov esi,[ni_addend+rcx*4]
    cmp edx,NS_LINEAR
    je .ok
    cmp edx,NS_LITERAL
    jne .no
    xor eax,eax
    mov esi,[ni_upper+rcx*4]
.ok:
    stc
    ret
.skip:
    mov eax,[ni_store_size+rcx*4]
    test eax,eax
    jz .empty
    mov rdx,[ni_store_pos+rcx*8]
    sub eax,2
    mov byte [rdx],0xeb
    mov [rdx+1],al
.empty:
    ret

; EBP is the field being formatted. Compute the u32 directly from the
; slot and its current coefficients, preserving the shared output cursor.
ns_virtual_dump:
    cmp ebp,[ns_meta+16]
    jne .progression
    cmp byte [ns_blob+ns_virtual_tie-ns_rt],0
    je .no
    cmp byte [ns_blob+ns_virtual_tie-ns_rt],2
    jne .xor
    nsraw 0x8d,0x83
    xor eax,eax
    cmp dword [ni_form+rbp*4],NS_COUNTER
    je .bias
    mov eax,[ni_addend+rbp*4]
.bias:
    stosd
    nsraw 0x81,0xfb
    mov eax,[ns_blob+ns_override_slot-ns_rt]
    stosd
    nsraw 0x41,0x0f,0x44,0x87
    mov eax,NS_OVERRIDE
    stosd
    stc
    ret
.xor:
    nsraw 0x89,0xd8,0x41,0x03,0x87
    mov eax,JT_BIAS
    stosd
    nsraw 0x41,0x33,0x84,0x9f
    imul eax,ebp,NS_SLOTS*4
    add eax,NS_COL
    stosd
    stc
    ret
.progression:
    mov eax,NS_DRIFT+8
    cmp ebp,[ns_meta+12]
    je .emit
    bt [ns_sources],ebp
    jnc .no
    add eax,8
.emit:
    mov edx,eax
    nsraw 0x41,0x8b,0x87
    mov eax,edx
    stosd
    nsraw 0x0f,0xaf,0xc3,0x41,0x03,0x87
    lea eax,[rdx+4]
    stosd
    stc
    ret
.no:
    clc
    ret
