; Memory management utilities for Void compiler
; Simple arena allocator for parser and code generation

%ifndef __MEMORY_ASM__
%define __MEMORY_ASM__

BITS 64
DEFAULT REL

section .data
    arena_start dq 0
    arena_ptr dq 0
    arena_size dq 0

section .text

; Initialize memory arena
; rdi = starting address
; rsi = size in bytes
init_arena:
    mov [arena_start], rdi
    mov [arena_ptr], rdi
    mov [arena_size], rsi
    ret

; Allocate memory from arena
; rdi = size in bytes
; returns: rax = pointer to allocated memory
arena_alloc:
    mov rax, [arena_ptr]
    mov rbx, rax
    add rbx, rdi
    
    ; Check if we have enough space
    mov rcx, [arena_start]
    add rcx, [arena_size]
    cmp rbx, rcx
    jg .out_of_memory
    
    ; Update arena pointer
    mov [arena_ptr], rbx
    ret

.out_of_memory:
    ; TODO: Handle out of memory error
    xor rax, rax
    ret

; Allocate and zero memory
; rdi = size in bytes
arena_calloc:
    push rdi
    call arena_alloc
    pop rdi
    
    test rax, rax
    jz .done
    
    ; Zero the memory
    push rdi
    push rax
    mov rcx, rdi
    mov rdi, rax
    xor al, al
    rep stosb
    pop rax
    pop rdi
    
.done:
    ret

; Reset arena (free all allocations)
arena_reset:
    mov rax, [arena_start]
    mov [arena_ptr], rax
    ret

; Allocate aligned memory
; rdi = size in bytes
; rsi = alignment (must be power of 2)
arena_alloc_aligned:
    ; Get current pointer
    mov rax, [arena_ptr]
    
    ; Calculate aligned address
    mov rbx, rax
    add rbx, rsi
    dec rbx
    xor rdx, rdx
    mov rcx, rsi
    div rcx
    mul rcx
    mov rbx, rax
    
    ; Check space
    add rbx, rdi
    mov rcx, [arena_start]
    add rcx, [arena_size]
    cmp rbx, rcx
    jg .out_of_memory_aligned
    
    ; Store aligned pointer
    mov [arena_ptr], rbx
    mov rax, [arena_ptr]
    sub rax, rdi
    ret

.out_of_memory_aligned:
    xor rax, rax
    ret

%endif ; __MEMORY_ASM__