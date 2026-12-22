; Void Frontend Shell: typescript (x64 Assembly)
; Lowers the typescript language subset into unified Void IR.

bits 64
default rel

section .data
    typescript_frontend_initialized dq 0
    typescript_frontend_last_source_ptr dq 0
    typescript_frontend_last_source_len dq 0
    typescript_frontend_last_module_name dq 0

section .text

global void_frontend_typescript_init
void_frontend_typescript_init:
    mov qword [typescript_frontend_initialized], 1
    mov qword [typescript_frontend_last_source_ptr], 0
    mov qword [typescript_frontend_last_source_len], 0
    mov qword [typescript_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_typescript_is_ready
void_frontend_typescript_is_ready:
    mov rax, [typescript_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_typescript_lower_module
void_frontend_typescript_lower_module:
    cmp qword [typescript_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [typescript_frontend_last_module_name], rcx
    mov [typescript_frontend_last_source_ptr], rdx
    mov [typescript_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_typescript_lower_expr
void_frontend_typescript_lower_expr:
    cmp qword [typescript_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [typescript_frontend_last_source_ptr], rcx
    mov [typescript_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
