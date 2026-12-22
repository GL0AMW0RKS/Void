; Void Frontend Shell: java (x64 Assembly)
; Lowers the java language subset into unified Void IR.

bits 64
default rel

section .data
    java_frontend_initialized dq 0
    java_frontend_last_source_ptr dq 0
    java_frontend_last_source_len dq 0
    java_frontend_last_module_name dq 0

section .text

global void_frontend_java_init
void_frontend_java_init:
    mov qword [java_frontend_initialized], 1
    mov qword [java_frontend_last_source_ptr], 0
    mov qword [java_frontend_last_source_len], 0
    mov qword [java_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_java_is_ready
void_frontend_java_is_ready:
    mov rax, [java_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_java_lower_module
void_frontend_java_lower_module:
    cmp qword [java_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [java_frontend_last_module_name], rcx
    mov [java_frontend_last_source_ptr], rdx
    mov [java_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_java_lower_expr
void_frontend_java_lower_expr:
    cmp qword [java_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [java_frontend_last_source_ptr], rcx
    mov [java_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
