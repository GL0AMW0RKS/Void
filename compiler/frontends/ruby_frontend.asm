; Void Frontend Shell: ruby (x64 Assembly)
; Lowers the ruby language subset into unified Void IR.

bits 64
default rel

section .data
    ruby_frontend_initialized dq 0
    ruby_frontend_last_source_ptr dq 0
    ruby_frontend_last_source_len dq 0
    ruby_frontend_last_module_name dq 0

section .text

global void_frontend_ruby_init
void_frontend_ruby_init:
    mov qword [ruby_frontend_initialized], 1
    mov qword [ruby_frontend_last_source_ptr], 0
    mov qword [ruby_frontend_last_source_len], 0
    mov qword [ruby_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_ruby_is_ready
void_frontend_ruby_is_ready:
    mov rax, [ruby_frontend_initialized]
    ret

global void_frontend_ruby_lower_module
void_frontend_ruby_lower_module:
    cmp qword [ruby_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [ruby_frontend_last_module_name], rcx
    mov [ruby_frontend_last_source_ptr], rdx
    mov [ruby_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

global void_frontend_ruby_lower_expr
void_frontend_ruby_lower_expr:
    cmp qword [ruby_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [ruby_frontend_last_source_ptr], rcx
    mov [ruby_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
