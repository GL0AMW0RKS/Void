; Void Frontend Shell: perl (x64 Assembly)
; Lowers the perl language subset into unified Void IR.

bits 64
default rel

section .data
    perl_frontend_initialized dq 0
    perl_frontend_last_source_ptr dq 0
    perl_frontend_last_source_len dq 0
    perl_frontend_last_module_name dq 0

section .text

global void_frontend_perl_init
void_frontend_perl_init:
    mov qword [perl_frontend_initialized], 1
    mov qword [perl_frontend_last_source_ptr], 0
    mov qword [perl_frontend_last_source_len], 0
    mov qword [perl_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_perl_is_ready
void_frontend_perl_is_ready:
    mov rax, [perl_frontend_initialized]
    ret

global void_frontend_perl_lower_module
void_frontend_perl_lower_module:
    cmp qword [perl_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [perl_frontend_last_module_name], rcx
    mov [perl_frontend_last_source_ptr], rdx
    mov [perl_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

global void_frontend_perl_lower_expr
void_frontend_perl_lower_expr:
    cmp qword [perl_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [perl_frontend_last_source_ptr], rcx
    mov [perl_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
