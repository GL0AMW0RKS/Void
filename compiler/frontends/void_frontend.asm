; Void Frontend Shell: void (x64 Assembly)
; Lowers the void language subset into unified Void IR.

bits 64
default rel

section .data
    void_frontend_initialized dq 0
    void_frontend_last_source_ptr dq 0
    void_frontend_last_source_len dq 0
    void_frontend_last_module_name dq 0

section .text

global void_frontend_void_init
void_frontend_void_init:
    mov qword [void_frontend_initialized], 1
    mov qword [void_frontend_last_source_ptr], 0
    mov qword [void_frontend_last_source_len], 0
    mov qword [void_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_void_is_ready
void_frontend_void_is_ready:
    mov rax, [void_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_void_lower_module
void_frontend_void_lower_module:
    cmp qword [void_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [void_frontend_last_module_name], rcx
    mov [void_frontend_last_source_ptr], rdx
    mov [void_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_void_lower_expr
void_frontend_void_lower_expr:
    cmp qword [void_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [void_frontend_last_source_ptr], rcx
    mov [void_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
