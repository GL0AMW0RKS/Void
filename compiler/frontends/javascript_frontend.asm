; Void Frontend Shell: javascript (x64 Assembly)
; Lowers the javascript language subset into unified Void IR.

bits 64
default rel

section .data
    javascript_frontend_initialized dq 0
    javascript_frontend_last_source_ptr dq 0
    javascript_frontend_last_source_len dq 0
    javascript_frontend_last_module_name dq 0

section .text

global void_frontend_javascript_init
void_frontend_javascript_init:
    mov qword [javascript_frontend_initialized], 1
    mov qword [javascript_frontend_last_source_ptr], 0
    mov qword [javascript_frontend_last_source_len], 0
    mov qword [javascript_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_javascript_is_ready
void_frontend_javascript_is_ready:
    mov rax, [javascript_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_javascript_lower_module
void_frontend_javascript_lower_module:
    cmp qword [javascript_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [javascript_frontend_last_module_name], rcx
    mov [javascript_frontend_last_source_ptr], rdx
    mov [javascript_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_javascript_lower_expr
void_frontend_javascript_lower_expr:
    cmp qword [javascript_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [javascript_frontend_last_source_ptr], rcx
    mov [javascript_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
