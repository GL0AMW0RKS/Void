; Pure unary prefix with transition v' = A*v + B*k + C over Z/(2^64).
; Require the ownership, exact loop shape and seed checked by prefix_analyze.
; Keep prefix metadata intact for the separate grouped reduction optimizer.
section .bss
aff_table resq 512
aff_patch resq 512
aff_pool resb 65536 + 8*63*24
aff_next resq 1
aff_count resd 1
aff_fast resb 512
alignb 8
aff_a resq 1
aff_b resq 1
aff_c resq 1
section .text
try_affine:
    mov qword [aff_table+rbx*8],0
    mov r8,[prefix_root+rbx*8]
    test r8,r8
    jz .no
    mov r9,[r8+8]
    mov r10,[prefix_index+rbx*8]
    mov qword [aff_a],0
    mov qword [aff_b],0
    mov qword [aff_c],0
    mov rdi,[prefix_step+rbx*8]
    mov esi,1
    call aff_collect
    test eax,eax
    jz .no
    mov rdi,[r8+16]
    call get_expr_ptr_codegen
    mov r11,[rax+8]
    mov rdx,[code_buffer_ptr]
    cmp qword [aff_a],1
    je .sum
    cmp qword [aff_a],0
    je .last
    ; Wrappers share their root's immutable table via a relative LEA.
    xor ecx,ecx
.find:
    cmp rcx,rbx
    je .allocate
    cmp [prefix_root+rcx*8],r8
    je .reuse
    inc ecx
    jmp .find
.allocate:
    cmp dword [aff_count],8
    jae .no
    inc dword [aff_count]
    mov r8,[aff_next]
    jmp .emit
.reuse:
    mov r8,[aff_table+rcx*8]
    test r8,r8
    jz .no
.emit:
    call aff_entry
    mov [aff_table+rbx*8],r8
    lea rax,[aff_pool]
    cmp r8,rax
    je .wide
    lea rdi,[aff_power]
    mov esi,aff_end-aff_power
    call write_template
    mov [rdx+aff_seed-aff_power],r11
    mov rax,[prefix_bias+rbx*8]
    mov [rdx+aff_bias-aff_power],rax
    lea rax,[rdx+aff_disp-aff_power]
    mov [aff_patch+rbx*8],rax
    cmp r8,[aff_next]
    jne .ok
    ; Compose two equal length L blocks. The second starts at k+L.
    ; (A,B,C) -> (A*A, (A+1)*B, (A+1)*C+B*L).
    mov rax,[aff_a]
    mov rcx,[aff_b]
    mov rdx,[aff_c]
    mov r9d,1
.double:
    mov [r8],rax
    mov [r8+8],rcx
    mov [r8+16],rdx
    add r8,24
    lea r10,[rax+1]
    imul rdx,r10
    mov r11,rcx
    imul r11,r9
    add rdx,r11
    imul rcx,r10
    imul rax,rax
    add r9,r9
    jns .double
    mov [aff_next],r8
    jmp .ok
.wide:
    lea rdi,[aff_byte]
    mov esi,aff_byte_end-aff_byte
    call write_template
    mov [rdx+aff_byte_seed-aff_byte],r11
    mov rax,[prefix_bias+rbx*8]
    mov [rdx+aff_byte_bias-aff_byte],rax
    lea rax,[rdx+aff_byte_disp-aff_byte]
    mov [aff_patch+rbx*8],rax
    cmp r8,[aff_next]
    jne .ok
    ; A single 64 KiB table budget per image. Each successive row
    ; composes another copy of the unit transform, including its length.
    mov r9,[aff_a]
    mov r10,[aff_b]
    mov r11,[aff_c]
    mov edi,1
.row:
    mov eax,1
    xor ecx,ecx
    xor edx,edx
    xor esi,esi
    push rbx
    mov ebx,256
.digit:
    mov [r8],rax
    mov [r8+8],rcx
    mov [r8+16],rdx
    mov [r8+24],rsi
    add r8,32
    imul rax,r9
    imul rcx,r9
    add rcx,r10
    imul rdx,r9
    add rdx,r11
    push rax
    mov rax,rsi
    imul rax,r10
    add rdx,rax
    pop rax
    add rsi,rdi
    dec ebx
    jnz .digit
    pop rbx
    mov r9,rax
    mov r10,rcx
    mov r11,rdx
    mov rdi,rsi
    test rdi,rdi
    jnz .row
    mov [aff_next],r8
    jmp .ok
.sum:
    call aff_entry
    lea rdi,[aff_sum]
    mov esi,aff_sum_end-aff_sum
    call write_template
    add r11,[prefix_bias+rbx*8]
    mov [rdx+aff_sum_seed-aff_sum],r11
    mov rax,[aff_b]
    mov [rdx+aff_sum_b-aff_sum],rax
    mov rax,[aff_c]
    mov [rdx+aff_sum_c-aff_sum],rax
    jmp .ok
.last:
    call aff_entry
    lea rdi,[aff_last]
    mov esi,aff_last_end-aff_last
    call write_template
    add r11,[prefix_bias+rbx*8]
    mov [rdx+aff_last_seed-aff_last],r11
    mov rax,[aff_b]
    mov [rdx+aff_last_b-aff_last],rax
    mov rax,[aff_c]
    add rax,[prefix_bias+rbx*8]
    mov [rdx+aff_last_c-aff_last],rax
.ok:
    mov byte [aff_fast+rbx],1
    mov eax,1
    ret
.no:
    xor eax,eax
    ret

; Public SysV entry falls straight into the internal entry. Calls from
; Void already pass rcx and skip the three-byte argument shuffle.
aff_entry:
    mov rax,[unix_target]
    dec rax
    cmp rax,1
    ja .done
    mov rax,[function_offsets+rbx*8]
    mov [ux_exports+rbx*8],rax
    add qword [function_offsets+rbx*8],3
    mov word [rdx],0x8948
    mov byte [rdx+2],0xf9         ; mov rcx,rdi
    add rdx,3
    mov [code_buffer_ptr],rdx
.done:
    ret

; rsi scales the subtree. Reject even a zero-weight unsupported child:
; it may divide by zero or otherwise fail under eager evaluation.
aff_collect:
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_VARIABLE
    je .var
    cmp qword [rax],EXPR_NUMBER
    je .num
    cmp qword [rax],EXPR_BINARY
    jne .no
    mov rcx,[rax+8]
    mov rdi,[rax+16]
    mov rdx,[rax+24]
    cmp rcx,OP_MUL
    je .mul
    cmp rcx,OP_ADD
    je .both
    cmp rcx,OP_SUB
    jne .no
    neg rsi
    xchg rdi,rdx
    push rdx
    call aff_collect
    pop rdi
    neg rsi
    test eax,eax
    jnz aff_collect
    ret
.both:
    push rdx
    call aff_collect
    pop rdi
    test eax,eax
    jnz aff_collect
    ret
.mul:
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    je .scale
    xchg rdi,rdx
    call get_expr_ptr_codegen
    cmp qword [rax],EXPR_NUMBER
    jne .no
.scale:
    push rsi
    imul rsi,[rax+8]
    mov rdi,rdx
    call aff_collect
    pop rsi
    ret
.var:
    cmp [rax+8],r9
    je .value
    cmp [rax+8],r10
    jne .no
    add [aff_b],rsi
    jmp .yes
.value:
    add [aff_a],rsi
    jmp .yes
.num:
    mov rax,[rax+8]
    imul rax,rsi
    add [aff_c],rax
.yes:
    mov eax,1
    ret
.no:
    xor eax,eax
    ret

; Internal argument rcx, signed nonpositive bounds imply zero iterations.
aff_sum:
    mov r8,strict qword 0
aff_sum_seed equ $-8
    test rcx,rcx
    jle .done
    lea rax,[rcx-1]
    mul rcx
    shrd rax,rdx,1             ; keep bit 64 before reducing modulo 2^64
    mov r9,strict qword 0
aff_sum_b equ $-8
    imul rax,r9
    add r8,rax
    mov r9,strict qword 0
aff_sum_c equ $-8
    imul rcx,r9
    add r8,rcx
.done:
    mov rax,r8
    ret
aff_sum_end:
aff_last:
    mov rax,strict qword 0
aff_last_seed equ $-8
    test rcx,rcx
    jle .done
    dec rcx
    mov rax,strict qword 0
aff_last_b equ $-8
    imul rax,rcx
    mov rdx,strict qword 0
aff_last_c equ $-8
    add rax,rdx
.done:
    ret
aff_last_end:
aff_power:
    mov rax,strict qword 0
aff_seed equ $-8
    test rcx,rcx
    jle .done
    xor r8d,r8d                ; applied length k
    lea r9,[rel aff_end]
aff_disp equ $-4
.loop:
    bsf rdx,rcx
    lea rdx,[rdx+rdx*2]
    imul rax,[r9+rdx*8]
    mov r10,[r9+rdx*8+8]
    imul r10,r8
    add rax,[r9+rdx*8+16]
    add rax,r10
    lea r11,[rcx-1]
    add r8,rcx
    and rcx,r11
    sub r8,rcx
    test rcx,rcx
    jnz .loop
.done:
    mov rdx,strict qword 0
aff_bias equ $-8
    add rax,rdx
    ret
aff_end:

; Append once after all functions so neither fall-through nor a linear
; disassembler encounters coefficients between executable instructions.
aff_flush:
    lea rsi,[aff_pool]
    cmp rsi,[aff_next]
    je .done
    mov rdi,[code_buffer_ptr]
    mov rdx,rdi
    sub rdx,rsi
    xor ecx,ecx
.next:
    mov r8,[aff_patch+rcx*8]
    test r8,r8
    jz .skip
    mov rax,[aff_table+rcx*8]
    add rax,rdx
    sub rax,r8
    sub rax,4
    mov [r8],eax
.skip:
    inc ecx
    cmp ecx,512
    jb .next
    mov rcx,[aff_next]
    sub rcx,rsi
    rep movsb
    mov [code_buffer_ptr],rdi
.done:
    ret

aff_byte:
    mov rax,strict qword 0
aff_byte_seed equ $-8
    test rcx,rcx
    jle .done
    xor r8d,r8d
    lea r9,[rel aff_byte_end]
aff_byte_disp equ $-4
.loop:
    movzx edx,cl
    shl edx,5
    imul rax,[r9+rdx]
    mov r10,[r9+rdx+8]
    imul r10,r8
    add rax,[r9+rdx+16]
    add rax,r10
    add r8,[r9+rdx+24]
    add r9,8192
    shr rcx,8
    jnz .loop
.done:
    mov rdx,strict qword 0
aff_byte_bias equ $-8
    add rax,rdx
    ret
aff_byte_end:
