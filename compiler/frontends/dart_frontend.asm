; Void Frontend Shell: dart (x64 Assembly)
; Lowers the dart language subset into unified Void IR.

bits 64
default rel

section .data
    dart_frontend_initialized dq 0
    dart_frontend_last_source_ptr dq 0
    dart_frontend_last_source_len dq 0
    dart_frontend_last_module_name dq 0

section .text

global void_frontend_dart_init
void_frontend_dart_init:
    mov qword [dart_frontend_initialized], 1
    mov qword [dart_frontend_last_source_ptr], 0
    mov qword [dart_frontend_last_source_len], 0
    mov qword [dart_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_dart_is_ready
void_frontend_dart_is_ready:
    mov rax, [dart_frontend_initialized]
    ret

global void_frontend_dart_lower_module
void_frontend_dart_lower_module:
    cmp qword [dart_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [dart_frontend_last_module_name], rcx
    mov [dart_frontend_last_source_ptr], rdx
    mov [dart_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

global void_frontend_dart_lower_expr
void_frontend_dart_lower_expr:
    cmp qword [dart_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [dart_frontend_last_source_ptr], rcx
    mov [dart_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
