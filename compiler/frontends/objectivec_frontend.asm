; Void Frontend Shell: objectivec (x64 Assembly)
; Lowers the objectivec language subset into unified Void IR.

bits 64
default rel

section .data
    objectivec_frontend_initialized dq 0
    objectivec_frontend_last_source_ptr dq 0
    objectivec_frontend_last_source_len dq 0
    objectivec_frontend_last_module_name dq 0

section .text

global void_frontend_objectivec_init
void_frontend_objectivec_init:
    mov qword [objectivec_frontend_initialized], 1
    mov qword [objectivec_frontend_last_source_ptr], 0
    mov qword [objectivec_frontend_last_source_len], 0
    mov qword [objectivec_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_objectivec_is_ready
void_frontend_objectivec_is_ready:
    mov rax, [objectivec_frontend_initialized]
    ret

global void_frontend_objectivec_lower_module
void_frontend_objectivec_lower_module:
    cmp qword [objectivec_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [objectivec_frontend_last_module_name], rcx
    mov [objectivec_frontend_last_source_ptr], rdx
    mov [objectivec_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

global void_frontend_objectivec_lower_expr
void_frontend_objectivec_lower_expr:
    cmp qword [objectivec_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [objectivec_frontend_last_source_ptr], rcx
    mov [objectivec_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
