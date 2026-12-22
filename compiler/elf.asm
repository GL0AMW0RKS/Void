; Linux ELF64 executable generator
; Builds a minimal static ELF that writes the aggregated print output and exits.

BITS 64
DEFAULT REL

global generate_elf

extern execute_program

%define PRINT_KIND_INT 1
%define PRINT_KIND_STRING 2

section .bss
    output_buffer resb 65536
    message_buffer resb 65536
    value_text_buffer resb 32

section .text

; rdi = checked program pointer
; returns: rax = ELF buffer pointer
;          rdx = ELF file size
generate_elf:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov rdi, r12
    call execute_program
    test rax, rax
    jz .error
    mov r12, rax

    ; Build one LF-terminated output blob from top-level print statements.
    mov r13, [r12]       ; print count
    mov r10, [r12+8]     ; kinds pointer
    mov r11, [r12+16]    ; values pointer
    lea r15, [message_buffer]
    xor r14, r14
    xor rbx, rbx

.message_loop:
    cmp rbx, r13
    jge .message_done
    mov rax, [r10+rbx*8]
    cmp rax, PRINT_KIND_STRING
    je .string_item

    mov rdi, [r11+rbx*8]
    lea rsi, [value_text_buffer]
    call int_to_str
    mov rsi, rax
    jmp .copy_chars

.string_item:
    mov rsi, [r11+rbx*8]

.copy_chars:
    mov al, [rsi]
    cmp al, 0
    je .line_done
    mov [r15], al
    inc r15
    inc rsi
    inc r14
    jmp .copy_chars

.line_done:
    mov byte [r15], 10
    inc r15
    inc r14
    inc rbx
    jmp .message_loop

.message_done:
    lea rdi, [output_buffer]

    ; ==================== ELF Header ====================
    mov dword [rdi], 0x464C457F         ; 0x7F 'ELF'
    mov byte [rdi+4], 2                 ; ELFCLASS64
    mov byte [rdi+5], 1                 ; ELFDATA2LSB
    mov byte [rdi+6], 1                 ; EV_CURRENT
    mov byte [rdi+7], 0                 ; SYSV ABI
    mov qword [rdi+8], 0
    mov dword [rdi+8], 0

    mov word [rdi+16], 2                ; ET_EXEC
    mov word [rdi+18], 62               ; EM_X86_64
    mov dword [rdi+20], 1               ; EV_CURRENT
    mov qword [rdi+24], 0x0000000000400080 ; entry
    mov qword [rdi+32], 64              ; program header offset
    mov qword [rdi+40], 0               ; section header offset
    mov dword [rdi+48], 0               ; flags
    mov word [rdi+52], 64               ; ehsize
    mov word [rdi+54], 56               ; phentsize
    mov word [rdi+56], 1                ; phnum
    mov word [rdi+58], 0                ; shentsize
    mov word [rdi+60], 0                ; shnum
    mov word [rdi+62], 0                ; shstrndx

    ; ==================== Program Header ====================
    ; One loadable segment covering headers + code + message
    mov dword [rdi+64], 1               ; PT_LOAD
    mov dword [rdi+68], 5               ; PF_R | PF_X
    mov qword [rdi+72], 0               ; p_offset
    mov qword [rdi+80], 0x0000000000400000 ; p_vaddr
    mov qword [rdi+88], 0x0000000000400000 ; p_paddr

    mov rax, r14
    add rax, 0x80 + 36                  ; headers + code + message
    mov qword [rdi+96], rax             ; p_filesz
    mov qword [rdi+104], rax            ; p_memsz
    mov qword [rdi+112], 0x1000         ; p_align

    ; ==================== Code ====================
    lea rdi, [output_buffer + 0x80]

    ; mov eax, 1
    mov byte [rdi], 0xB8
    mov dword [rdi+1], 1

    ; mov edi, 1
    mov byte [rdi+5], 0xBF
    mov dword [rdi+6], 1

    ; movabs rsi, <message addr>
    mov word [rdi+10], 0xBE48
    mov qword [rdi+12], 0x00000000004000A4

    ; mov edx, <message len>
    mov byte [rdi+20], 0xBA
    mov dword [rdi+21], r14d

    ; syscall
    mov word [rdi+25], 0x050F

    ; mov eax, 60
    mov byte [rdi+27], 0xB8
    mov dword [rdi+28], 60

    ; xor edi, edi
    mov word [rdi+32], 0xFF31

    ; syscall
    mov word [rdi+34], 0x050F

    ; ==================== Message ====================
    lea rdi, [output_buffer + 0xA4]
    lea rsi, [message_buffer]
    mov rdx, r14
    call memcpy

    lea rax, [output_buffer]
    add r14, 0xA4
    mov rdx, r14

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.error:
    xor rax, rax
    xor rdx, rdx
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; rdi = destination
; rsi = source
; rdx = count
memcpy:
    mov rcx, rdx
    test rcx, rcx
    jz .done
.copy:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    dec rcx
    jnz .copy
.done:
    ret

; rdi = integer value
; rsi = buffer
; returns: rax = pointer to string
int_to_str:
    mov rax, rdi
    mov rdi, rsi
    add rdi, 20
    mov byte [rdi], 0
    mov rcx, 10
    xor r8, r8
    test rax, rax
    jns .positive
    neg rax
    mov r8, 1
.positive:
.convert:
    dec rdi
    xor rdx, rdx
    div rcx
    add dl, '0'
    mov [rdi], dl
    test rax, rax
    jnz .convert
    test r8, r8
    jz .done
    dec rdi
    mov byte [rdi], '-'
.done:
    mov rax, rdi
    ret
