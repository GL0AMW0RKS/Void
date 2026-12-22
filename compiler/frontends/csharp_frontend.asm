; Void Frontend Shell: csharp (x64 Assembly)
; Lowers the csharp language subset into unified Void IR.

bits 64
default rel

section .data
    csharp_frontend_initialized dq 0
    csharp_frontend_last_source_ptr dq 0
    csharp_frontend_last_source_len dq 0
    csharp_frontend_last_module_name dq 0

section .text

global void_frontend_csharp_init
void_frontend_csharp_init:
    mov qword [csharp_frontend_initialized], 1
    mov qword [csharp_frontend_last_source_ptr], 0
    mov qword [csharp_frontend_last_source_len], 0
    mov qword [csharp_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_csharp_is_ready
void_frontend_csharp_is_ready:
    mov rax, [csharp_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_csharp_lower_module
void_frontend_csharp_lower_module:
    cmp qword [csharp_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [csharp_frontend_last_module_name], rcx
    mov [csharp_frontend_last_source_ptr], rdx
    mov [csharp_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_csharp_lower_expr
void_frontend_csharp_lower_expr:
    cmp qword [csharp_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [csharp_frontend_last_source_ptr], rcx
    mov [csharp_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
