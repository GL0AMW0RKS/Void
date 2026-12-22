; String utilities for Void compiler

%ifndef __STRINGS_ASM__
%define __STRINGS_ASM__

BITS 64
DEFAULT REL

section .text

; Calculate string length
; rdi = null-terminated string
; returns: rax = length
strlen:
    mov rax, rdi
.search:
    cmp byte [rax], 0
    je .found
    inc rax
    jmp .search
.found:
    sub rax, rdi
    ret

; Copy string
; rdi = destination
; rsi = source
strcpy:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    test al, al
    jnz strcpy
    ret

; Compare strings
; rdi = string1
; rsi = string2
; returns: rax = 0 if equal, negative if str1 < str2, positive if str1 > str2
strcmp:
    push rbx
.compare:
    mov al, [rdi]
    mov bl, [rsi]
    cmp al, bl
    jne .different
    test al, al
    jz .equal
    inc rdi
    inc rsi
    jmp .compare
.different:
    sub al, bl
    movsx rax, al
    pop rbx
    ret
.equal:
    xor rax, rax
    pop rbx
    ret

; Copy memory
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

; Fill memory with byte
; rdi = destination
; rsi = byte value (lower 8 bits)
; rdx = count
memset:
    mov rcx, rdx
    test rcx, rcx
    jz .done
    mov al, sil
.fill:
    mov [rdi], al
    inc rdi
    dec rcx
    jnz .fill
.done:
    ret

; Convert integer to string
; rdi = integer value
; rsi = buffer (at least 21 bytes for 64-bit)
; returns: rax = pointer to string
int_to_str:
    mov rax, rdi
    mov rdi, rsi
    add rdi, 20          ; start from end
    mov byte [rdi], 0    ; null terminator
    mov rcx, 10          ; base 10
    mov r8, 0            ; negative flag
    
    ; Check if negative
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
    
    ; Add minus sign if negative
    test r8, r8
    jz .done
    dec rdi
    mov byte [rdi], '-'
    
.done:
    mov rax, rdi
    ret

; Compare string with literal
; rdi = string
; rsi = literal (null-terminated)
; returns: rax = 1 if equal, 0 otherwise
str_eq_literal:
    push rbx
    push rdi
    push rsi
    
.loop:
    mov al, [rdi]
    mov bl, [rsi]
    cmp al, bl
    jne .not_equal
    test al, al
    jz .equal
    inc rdi
    inc rsi
    jmp .loop
    
.equal:
    mov rax, 1
    jmp .done
    
.not_equal:
    xor rax, rax
    
.done:
    pop rsi
    pop rdi
    pop rbx
    ret

%endif ; __STRINGS_ASM__
