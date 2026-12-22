; Void Frontend Shell: html (x64 Assembly)
; Lowers the html language subset into unified Void IR.

bits 64
default rel

section .data
    html_frontend_initialized dq 0
    html_frontend_last_source_ptr dq 0
    html_frontend_last_source_len dq 0
    html_frontend_last_module_name dq 0

section .text

global void_frontend_html_init
void_frontend_html_init:
    mov qword [html_frontend_initialized], 1
    mov qword [html_frontend_last_source_ptr], 0
    mov qword [html_frontend_last_source_len], 0
    mov qword [html_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_html_is_ready
void_frontend_html_is_ready:
    mov rax, [html_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_html_lower_module
void_frontend_html_lower_module:
    cmp qword [html_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [html_frontend_last_module_name], rcx
    mov [html_frontend_last_source_ptr], rdx
    mov [html_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_html_lower_expr
void_frontend_html_lower_expr:
    cmp qword [html_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [html_frontend_last_source_ptr], rcx
    mov [html_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
