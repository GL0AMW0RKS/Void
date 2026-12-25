; System V AMD64: int void_run_<state>(int output_fd).
; Each call owns a fresh zeroed mapping. The private 16-byte prefix
; holds an unwind point and the borrowed fd. No host globals are used.
extern ns_names, ns_has_input, nf_active
ux_state_object:
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    push rdi
    push rdx                 ; remaining words for void_feed_*
    push rsi                 ; current input pointer
    xor edi,edi
    mov esi,strict dword 0
.size equ $-4
    mov edx,3
    mov r10d,0x22
.flags equ $-4
    mov r8,-1
    xor r9d,r9d
    mov eax,9
.map equ $-4
    syscall
    jc .failed
    test rax,rax
    jle .failed
    lea r15,[rax+16]
.enter:
    mov [r15-16],rsp
    mov edx,[rsp+16]
    mov [r15-8],edx
    call ux_state_main
    mov ebp,eax
    jmp .cleanup
.unwind:
    ; A bad slot or a failed write may be nested inside generated loops.
    mov rsp,[r15-16]
    mov ebp,1
.cleanup:
    mov rdi,[r15+JT_PTR+8]
    test rdi,rdi
    jz .arena
    ; A family switch can put a different entry from the same page first.
    and rdi,-4096
    mov esi,4096
    call .release
.arena:
    cmp byte [r15-4],0
    jne .borrowed
    lea rdi,[r15-16]
    mov esi,strict dword 0
.length equ $-4
    call .release
.borrowed:
    mov eax,ebp
    jmp .return
.release:
    mov eax,11
.unmap equ $-4
    syscall
    jc .cleanup_error
    test rax,rax
    jz .released
.cleanup_error:
    mov ebp,1
.released:
    ret
.failed:
    mov eax,1
.return:
    add rsp,24
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret
; Optional caller-owned scratch. Calls still start from the initial state.
; void_work_NAME(fd, words, count, scratch, bytes), void_bytes_NAME().
ux_state_bytes:
    mov eax,strict dword 0
.size equ $-4
    ret
ux_state_work:
    test rcx,rcx
    jz .invalid
    cmp r8,strict qword 0
.size equ $-4
    jb .invalid
    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15
    push rdi
    push rdx
    push rsi
    lea r15,[rcx+16]
    mov rdi,rcx
    mov ecx,strict dword 0
.qwords equ $-4
    xor eax,eax
    rep stosq
    ; Folded reductions never touch row storage. Clear the JIT state
    ; separately in that case, including pointers before any unwind.
    lea rdi,[r15+JT_BASE]
    mov ecx,JT_SIZE/8
    rep stosq
    mov byte [r15-4],1
    jmp ux_state_object.enter
.invalid:
    mov eax,1
    ret
ux_state_object_end:

ux_borrow_fd:
    mov edi,[r15-8]
    nop
%if $-ux_borrow_fd != 5
    %error Output fd replacement must fit mov edi,imm32
%endif
ux_bind_state_object:
    lea rdi,[code_buffer+ux_flush_fd-ux_state]
    lea rsi,[ux_borrow_fd]
    mov ecx,5
    rep movsb
    mov byte [code_buffer+ux_state_fail-ux_state],0xe9
    mov dword [code_buffer+ux_state_fail-ux_state+1],ux_state_object.unwind-ux_state_fail-5
    mov eax,[ns_group_bytes]
    add eax,NS_BYTES+8+65536+16+4095
    and eax,-4096
    mov [code_buffer+ux_state_object.size-ux_state],eax
    mov [code_buffer+ux_state_object.length-ux_state],eax
    mov [code_buffer+ux_state_bytes.size-ux_state],eax
    mov [code_buffer+ux_state_work.size-ux_state],eax
    cmp byte [nf_active],0
    je .all
    ; The generated prologue fills NS_BEST and seeds NS_RNG. Only
    ; variables, counts, dirty flags and plan state must start zero.
    mov eax,16+NS_RNG
.all:
    shr eax,3
    mov [code_buffer+ux_state_work.qwords-ux_state],eax
    cmp qword [unix_target],2
    jne .done
    mov dword [code_buffer+ux_state_object.map-ux_state],0x20000c5
    mov dword [code_buffer+ux_state_object.flags-ux_state],0x1002
    mov dword [code_buffer+ux_state_object.unmap-ux_state],0x2000049
.done:
    ret

; State identifiers may be 63 bytes, so form the prefixed symbol directly
; in the object string table rather than in a 64-byte function name slot.
ux_export_state_object:
    push r13
    mov qword [current_function_count],3
    mov word [function_external],0
    mov byte [function_external+2],0
    mov qword [ux_exports+8],ux_state_work-ux_state
    mov qword [ux_exports+16],ux_state_bytes-ux_state
    mov qword [external_count],0
    mov qword [ux_exports],ux_state_object-ux_state
    xor ecx,ecx
    lea rdi,[ux_strtab]
    xor eax,eax
    stosb
.name:
    lea rax,[ux_strtab]
    mov rdx,rdi
    sub rdx,rax
    mov [ux_names+rcx*4],edx
    cmp qword [unix_target],2
    jne .prefix
    mov al,'_'
    stosb
.prefix:
    test ecx,ecx
    jz .primary
    cmp ecx,1
    jne .bytes
    mov rax,'void_wor'
    stosq
    mov al,'k'
    stosb
    jmp .suffix
.bytes:
    mov rax,'void_byt'
    stosq
    mov ax,'es'
    stosw
    jmp .suffix
.primary:
    cmp byte [ns_has_input],0
    je .run
    mov rax,'void_fee'
    stosq
    mov al,'d'
    stosb
    jmp .suffix
.run:
    mov rax,'void_run'
    stosq
.suffix:
    mov al,'_'
    stosb
    lea rsi,[ns_names]
.copy:
    lodsb
    stosb
    test al,al
    jnz .copy
    inc ecx
    cmp ecx,3
    jb .name
    lea rax,[ux_strtab]
    sub rdi,rax
    mov [ux_nstr],rdi
    cmp qword [unix_target],1
    jne .mach
    call ux_elf_object
    jmp .done
.mach:
    call ux_mach_object
.done:
    pop r13
    pop r12
    pop rbx
    ret
