; Read-only position-independent runtime. Private convention: rcx=data, rdx=size.
ux_write:
    mov rsi,rcx
    mov edi,1
.more:
    test rdx,rdx
    jz .done
    mov eax,1
ux_write_number equ $-4
    push rdx
    syscall
    pop rdx
    jc .done                    ; Darwin carry indicates errno
    test rax,rax
    jle .done                   ; Linux returns a negative errno
    add rsi,rax
    sub rdx,rax
    jmp .more
.done: ret
ux_print_int:
    sub rsp,32
    lea rsi,[rsp+32]
    mov r8,rax
    test rax,rax
    jns .digits
    neg rax
.digits:
    mov ecx,10
.loop:
    xor edx,edx
    div rcx
    add dl,'0'
    dec rsi
    mov [rsi],dl
    test rax,rax
    jnz .loop
    test r8,r8
    jns .write
    dec rsi
    mov byte [rsi],'-'
.write:
    lea rdx,[rsp+32]
    sub rdx,rsi
    mov rcx,rsi
    call ux_write
    add rsp,32
    ret
ux_output_end:
