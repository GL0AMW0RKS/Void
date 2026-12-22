; Void Frontend Shell: go (x64 Assembly)
; Lowers the go language subset into unified Void IR.

bits 64
default rel

section .data
    go_frontend_initialized dq 0
    go_frontend_last_source_ptr dq 0
    go_frontend_last_source_len dq 0
    go_frontend_last_module_name dq 0

section .text

global void_frontend_go_init
void_frontend_go_init:
    mov qword [go_frontend_initialized], 1
    mov qword [go_frontend_last_source_ptr], 0
    mov qword [go_frontend_last_source_len], 0
    mov qword [go_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_go_is_ready
void_frontend_go_is_ready:
    mov rax, [go_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_go_lower_module
void_frontend_go_lower_module:
    cmp qword [go_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [go_frontend_last_module_name], rcx
    mov [go_frontend_last_source_ptr], rdx
    mov [go_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_go_lower_expr
void_frontend_go_lower_expr:
    cmp qword [go_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [go_frontend_last_source_ptr], rcx
    mov [go_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
