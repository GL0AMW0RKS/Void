; Fuse a first top-level 0..N loop whose entire body is one put at
; the loop index. Before the loop no row has existed and no motion has
; accumulated. No field expression may contain a call (including RNG).
; Numeric expressions are position-independent and preserve ebx.
section .bss
ni_fused resb 1
alignb 4
ni_bulk resd 1
ni_puts resd 1
ni_start resq 1
ni_begin resq 1
ni_end resq 1
ni_var resd 1
ni_count resd 1
ni_calls resd 1
ni_fields resq NS_FIELDS
ni_size resd NS_FIELDS
ni_form resd NS_FIELDS
ni_factor resd NS_FIELDS
ni_addend resd NS_FIELDS
ni_upper resd NS_FIELDS
ni_rows resd 1
ni_loop_end resq 1
ni_store_pos resq NS_FIELDS
ni_store_size resd NS_FIELDS
ni_copy resb 65536
section .text

; rdx = first instruction of body. Carry means emitted, otherwise the
; ordinary loop and all existing fixups are untouched.
ns_try_init:
    cmp qword [ns_nesting],1
    jne .no
    cmp qword [ni_start],0
    je .no
    cmp dword [ni_puts],1
    jne .no
    cmp dword [ns_nbulk],0
    jne .no
    cmp dword [ns_meta+4],1
    jne .no
    cmp dword [ns_meta+NS_PLAN],0    ; pinned block tree needs a dirty queue
    jne .no
    cmp rdx,[ni_begin]
    jne .no
    cmp rdi,[ni_end]
    jne .no
    mov eax,[ns_meta+16]
    cmp dword [ni_form+rax*4],NS_COUNTER
    je .check_group
%ifndef VOID_DISABLE_SHIFTED_INIT
    cmp dword [ns_meta+24],1
    jne .no
    cmp dword [ni_form+rax*4],NS_LINEAR
    jne .no
    cmp dword [ni_factor+rax*4],1
    jne .no
    ; The largest tie must be strictly below UINT32_MAX.
    mov ecx,[ni_addend+rax*4]
    add ecx,[ni_count]
    jc .no
%else
    jmp .no
%endif
.check_group:
    mov ecx,[ns_meta+8]
    mov eax,[ni_upper+rcx*4]
    cmp eax,[ns_meta+24]
    jae .no
    ; Preserve fragments before rewriting. No branches or relative calls
    ; to the old loop may survive a successful match.
    mov rsi,[ni_begin]
    mov rcx,rdi
    sub rcx,rsi
    lea rdi,[ni_copy]
    rep movsb
    mov byte [ni_fused],1
    mov eax,[ni_count]
    mov [ni_rows],eax
    mov rdi,[ni_start]
    nsraw 0x31,0xdb                ; xor ebx,ebx
    mov r12,rdi
    xor ebp,ebp
    ; Arbitrary scalar expressions may read the loop index from its slot.
    mov ecx,[ns_meta]
.check:
    dec ecx
    cmp dword [ni_form+rcx*4],0
    je .save
    test ecx,ecx
    jnz .check
    jmp .field
.save:
    nsraw 0x41,0x89,0x9f
    mov eax,[ni_var]
    shl eax,2
    stosd
.field:
    mov [ni_store_pos+rbp*8],rdi
    mov eax,[ni_form+rbp*4]
    cmp eax,NS_COUNTER
    je .index
    cmp eax,NS_COUNTER_MASK
    je .masked
    cmp eax,NS_LINEAR
    je .linear
    cmp eax,NS_SCALED
    je .scaled
    cmp eax,NS_CYCLIC
    je .scaled
    cmp eax,NS_LITERAL
    jne .copy
    ; BSS starts at zero, so a literal zero column needs no stores.
    cmp dword [ni_upper+rbp*4],0
    je .next
.copy:
    mov rsi,[ni_fields+rbp*8]
    sub rsi,[ni_begin]
    lea rax,[ni_copy]
    add rsi,rax
    mov ecx,[ni_size+rbp*4]
    lea rax,[rdi+rcx]
    lea rdx,[ns_blob+65536-128]
    cmp rax,rdx
    jae ns_abort
    rep movsb
    jmp .value
.linear:
    cmp dword [ni_factor+rbp*4],1
    jne .multiply_add
    nsraw 0x8d,0x83                  ; lea eax,[rbx+offset]
    mov eax,[ni_addend+rbp*4]
    stosd
    jmp .value
.multiply_add:
    nsraw 0x69,0xc3
    mov eax,[ni_factor+rbp*4]
    stosd
    nsraw 0x05
    mov eax,[ni_addend+rbp*4]
    stosd
    jmp .value
.scaled:
    nsraw 0x69,0xc3              ; imul eax,ebx,factor
    mov eax,[ni_factor+rbp*4]
    stosd
    cmp dword [ni_form+rbp*4],NS_SCALED
    je .value
    jmp .mask
.masked:
    nsraw 0x89,0xd8
.mask:
    nsraw 0x25
    mov eax,[ni_upper+rbp*4]
    stosd
.value:
    nsraw 0x41,0x89,0x84,0x9f
    jmp .column
.index:
    nsraw 0x41,0x89,0x9c,0x9f
.column:
    mov eax,ebp
    shl eax,19
    add eax,NS_COL
    stosd
.next:
    mov rax,rdi
    sub rax,[ni_store_pos+rbp*8]
    mov [ni_store_size+rbp*4],eax
    inc ebp
    cmp ebp,[ns_meta]
    jb .field
    nsraw 0xff,0xc3,0x81,0xfb
    mov eax,[ni_count]
    stosd
    nsraw 0x0f,0x82
    mov rax,r12
    sub rax,rdi
    sub eax,4
    stosd
    mov [ni_loop_end],rdi
    ; Preserve the final value even though the induction slot is scoped.
    nsraw 0x41,0x89,0x9f
    mov eax,[ni_var]
    shl eax,2
    stosd
    ; Shifted ties cannot use order certificates that identify a tie
    ; with its slot. Publish the bias and defer the first root scan.
    mov eax,[ns_meta+16]
    cmp dword [ni_form+rax*4],NS_LINEAR
    jne .identity
    mov eax,[ni_addend+rax*4]
    push rax
    nsraw 0xb8
    pop rax
    stosd
    ns_call ns_rt_shifted_keys
    stc
    ret
.identity:
    ; If score = slot, each periodic group has its minimum in the
    ; first period and maximum in the last. Otherwise visit all keys.
%ifndef VOID_DISABLE_INITIAL_ORDER
%ifndef VOID_DISABLE_GROUP_ORDER
%ifndef VOID_DISABLE_GROUP_CHUNKS
%ifndef VOID_DISABLE_DENSE_ORDER
%ifndef VOID_DISABLE_CYCLIC_ORDER
    call ni_try_cycle
    jc .done
%endif
%endif
%endif
%endif
%endif
    mov r10d,[ni_count]
    xor r11d,r11d
    mov eax,[ns_meta+12]
    cmp dword [ni_form+rax*4],NS_COUNTER
    jne .keys
    mov ecx,[ns_meta+8]
    mov eax,1
    cmp dword [ni_form+rcx*4],NS_LITERAL
    je .period
    cmp dword [ni_form+rcx*4],NS_COUNTER_MASK
    jne .keys
    mov eax,[ni_upper+rcx*4]
    inc eax
.period:
    cmp eax,r10d
    jae .keys
    cmp dword [ns_meta+20],0
    je .min
    mov r11d,r10d
    sub r11d,eax
    jmp .keys
.min:
    mov r10d,eax
.keys:
    nsraw 0x41,0xba
    mov eax,r11d
    stosd
    nsraw 0x41,0xbb
    mov eax,r10d
    stosd
    ns_call ns_rt_initial_keys
%ifndef VOID_DISABLE_GROUP_CHUNKS
%ifndef VOID_DISABLE_GROUP_STRIDE
    ; The score may be arbitrary while membership still has a fixed
    ; stride. A chunk is aligned to every permitted power-of-two bound.
    cmp dword [ns_meta+NS_PLAN+4],0
    jne .skip_stride
    cmp dword [ni_count],4096
    jb .skip_stride
    mov eax,[ns_meta+24]
    cmp eax,2
    jb .skip_stride
    cmp eax,GM_GROUPS
    ja .skip_stride
    mov ecx,[ns_meta+8]
    cmp dword [ni_form+rcx*4],NS_COUNTER_MASK
    jne .skip_stride
    dec eax
    cmp eax,[ni_upper+rcx*4]
    jne .skip_stride
    nsraw 0x41,0xc7,0x87
    mov eax,GM_READY
    stosd
    mov eax,GM_STRIDE
    stosd
.skip_stride:
%endif
%endif
%ifndef VOID_DISABLE_INITIAL_ORDER
    cmp dword [ns_meta+NS_PLAN+4],0
    jne .done
    mov eax,[ns_meta+12]
    cmp dword [ni_form+rax*4],NS_COUNTER
    jne .done
    cmp dword [ns_meta+24],1
    jne .multi
    nsraw 0x41,0xc7,0x87
    mov eax,NS_ORDER
    stosd
    mov eax,1
    stosd
    jmp .done
.multi:
%ifndef VOID_DISABLE_GROUP_ORDER
%ifndef VOID_DISABLE_GROUP_CHUNKS
%ifndef VOID_DISABLE_DENSE_ORDER
    ; The group bound equals the proven power-of-two period. Every
    ; lane has at least one live slot, with score and tie equal to slot.
    cmp dword [ns_meta+20],0
    jne .done
    mov ecx,[ns_meta+8]
    cmp dword [ni_form+rcx*4],NS_COUNTER_MASK
    jne .done
    mov eax,[ni_upper+rcx*4]
    inc eax
    cmp eax,[ns_meta+24]
    jne .done
    cmp eax,GM_GROUPS
    ja .done
    cmp eax,[ni_count]
    ja .done
    ns_call ns_group_initial_order
%endif
%endif
%endif
.done:
%endif
    stc
    ret
.no:
    clc
    ret

; The terminal dump has no intervening observers. Keep rdi as a byte
; cursor, r9 as the triplet base and r14 as the last safe row start.
; A system write may clobber r9, so restore it on every flush.
ni_dump_enter:
    push r14
    lea r14,[r15+NS_BYTES+8+65532]
.limit equ $-4
    lea rax,[r13+NS_LINE_TABLE]
    call rax
    lea rdi,[r15+rbp+NS_BYTES+8]
    add r13,NS_LINE_RESERVED
ni_dump_enter_end:
ni_dump_reserve:
    cmp rdi,r14
    jbe .ready
    mov rbp,rdi
    sub rbp,r15
    sub ebp,NS_BYTES+8
    lea rax,[r13+NS_LINE_FLUSH-NS_LINE_RESERVED]
    call rax
    lea rax,[r13+NS_LINE_TABLE-NS_LINE_RESERVED]
    call rax
    lea rdi,[r15+NS_BYTES+8]
.ready:
ni_dump_leave:
    sub r13,NS_LINE_RESERVED
    mov rbp,rdi
    sub rbp,r15
    sub ebp,NS_BYTES+8
    pop r14
ni_dump_end:

; A surviving identity column equals the slot even across deletions.
; If the adjacent column started identical, compare its current u32
; before reusing the two formatted triplets. No speculative overreads.
ni_dump_pair:
    mov esi,[r15+rbx*4+NS_COL]
.offset equ $-4
    cmp ebx,1000
    jb .short
    imul rax,rbx,NS_DEC_MUL
    shr rax,NS_DEC_SHIFT
    imul edx,eax,1000
    mov ecx,ebx
    sub ecx,edx
    mov r8d,[r9+rcx*8+4]
    mov edx,[r9+rax*8]
    mov ecx,edx
    shr ecx,24
    mov [rdi],edx
    add rdi,rcx
    mov [rdi],r8d
    add rdi,4
    cmp esi,ebx
    jne .changed
    mov [rdi],edx
    add rdi,rcx
    mov [rdi],r8d
    add rdi,4
    jmp .done
.short:
    mov edx,[r9+rbx*8]
    mov [rdi],edx
    shr edx,24
    add rdi,rdx
    mov byte [rdi],10
    inc rdi
.changed:
    mov eax,esi
    call r13
.done:
ni_dump_pair_end:

ns_try_dump_pair:
    cmp byte [ni_fused],0
    je .no
    cmp dword [ni_puts],1
    jne .no
    lea eax,[rbp+1]
    cmp eax,[ns_meta]
    jae .no
    cmp dword [ni_form+rbp*4],NS_COUNTER
    jne .no
    cmp dword [ni_form+rax*4],NS_COUNTER
    jne .no
    bt [ns_written],ebp
    jc .no
    bt [ni_bulk],ebp
    jc .no
    bt [ni_bulk],eax
    jc .no
    lea rdx,[ns_blob+65536-128-(ni_dump_pair_end-ni_dump_pair)]
    cmp rdi,rdx
    ja .no
    mov rdx,rdi
    lea rsi,[ni_dump_pair]
    mov ecx,ni_dump_pair_end-ni_dump_pair
    rep movsb
    inc ebp
    shl eax,19
    add eax,NS_COL
    mov [rdx+ni_dump_pair.offset-ni_dump_pair],eax
    call ns_room
    stc
    ret
.no:
    clc
    ret

; For N=2^n, G=2^g <= N and odd C, s(i)=i*C mod N is bijective.
; In lane j the scores are exactly j*C mod G + t*G in sorted order.
; Emit only a checked inverse. A failed proof falls back to a key scan.
ni_try_cycle:
    cmp dword [ns_meta+NS_PLAN+4],0
    jne .no
    mov ecx,[ns_meta+24]
    cmp ecx,2
    jb .no
    cmp ecx,GM_GROUPS
    ja .no
    cmp ecx,[ni_count]
    ja .no
    mov edx,[ns_meta+8]
    cmp dword [ni_form+rdx*4],NS_COUNTER_MASK
    jne .no
    dec ecx
    cmp ecx,[ni_upper+rdx*4]
    jne .no
    mov edx,[ns_meta+12]
    cmp dword [ni_form+rdx*4],NS_CYCLIC
    jne .no
    mov ecx,[ni_count]
    dec ecx
    cmp ecx,[ni_upper+rdx*4]
    jne .no
    mov r8d,[ni_factor+rdx*4]
    test r8b,1
    jz .no
    ; x <- x * (2 - C*x) doubles the number of correct low bits.
    mov eax,1
%rep 5
    mov edx,eax
    imul edx,r8d
    neg edx
    add edx,2
    imul eax,edx
%endrep
    and eax,ecx
    mov edx,eax
    imul edx,r8d
    and edx,ecx
    cmp edx,1
    jne .no
    mov r10d,eax
    nsraw 0x41,0xb8
    mov eax,r8d
    stosd
    nsraw 0x41,0xb9
    mov eax,r10d
    stosd
    ns_call ns_group_initial_cycle
    stc
    ret
.no:
    clc
    ret

; Most identifiers and bounded scores need exactly two decimal triplets.
; A single unsigned guard handles both underflow and the third triplet.
; The full writer still sees the original zero-extended eax on a miss.
ni_dump_medium:
    lea edx,[rax-1000]
    cmp edx,999999-1000
    ja .other
    imul rdx,rax,NS_DEC_MUL
    shr rdx,NS_DEC_SHIFT
    imul ecx,edx,1000
    sub eax,ecx
    mov esi,[r9+rax*8+4]
    mov edx,[r9+rdx*8]
    mov [rdi],edx
    shr edx,24
    add rdi,rdx
    mov [rdi],esi
    add rdi,4
    jmp .done
.other:
    call r13
.done:

; Seven to ten digits. Split the low six digits from the leading
; 1..4294 without a data-dependent branch at one billion.
%if (1125899907*1000000 - (1 << 50)) < 0 || (1125899907*1000000 - (1 << 50)) > (((1 << 50)-1) / 0xffffffff)
    %error Invalid reciprocal for division by one million
%endif
ni_dump_long:
    imul rdx,rax,1125899907
    shr rdx,50
    ; Quotients for millions and thousands are independent. Each
    ; remainder is the difference of neighboring decimal groups.
    imul rsi,rax,NS_DEC_MUL
    shr rsi,NS_DEC_SHIFT
    imul ecx,esi,1000
    sub eax,ecx
    imul ecx,edx,1000
    sub esi,ecx
    mov r10d,[r9+rsi*8+4]
    mov r11d,[r9+rax*8+4]
%ifndef VOID_DISABLE_PREFIX_TABLE
    lea rdx,[rdx+rdx*4]
    movzx ecx,byte [r9+rdx+8004]
    mov edx,[r9+rdx+8000]
%else
    imul rax,rdx,NS_DEC_MUL
    shr rax,NS_DEC_SHIFT
    imul esi,eax,1000
    sub edx,esi
    mov esi,[r9+rdx*8+4]
    shl esi,8
    lea esi,[rsi+rax+48]
    mov edx,[r9+rdx*8]
    mov ecx,edx
    shr ecx,24
    mov r8d,4
    test eax,eax
    cmovnz edx,esi
    cmovnz ecx,r8d
%endif
    mov [rdi],edx
    add rdi,rcx
    mov [rdi],r10d
    mov [rdi+3],r11d
    add rdi,7
ni_dump_long_end:
%if ni_dump_long_end-ni_dump_long+2 > 127 || ni_dump_medium.done-ni_dump_medium > 127
    %error Decimal writer no longer fits inline short branches
%endif
