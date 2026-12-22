; Void Frontend Shell: swift (x64 Assembly)
; Lowers the swift language subset into unified Void IR.

bits 64
default rel

section .data
    swift_frontend_initialized dq 0
    swift_frontend_last_source_ptr dq 0
    swift_frontend_last_source_len dq 0
    swift_frontend_last_module_name dq 0

section .text

global void_frontend_swift_init
void_frontend_swift_init:
    mov qword [swift_frontend_initialized], 1
    mov qword [swift_frontend_last_source_ptr], 0
    mov qword [swift_frontend_last_source_len], 0
    mov qword [swift_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_swift_is_ready
void_frontend_swift_is_ready:
    mov rax, [swift_frontend_initialized]
    ret

global void_frontend_swift_lower_module
void_frontend_swift_lower_module:
    cmp qword [swift_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [swift_frontend_last_module_name], rcx
    mov [swift_frontend_last_source_ptr], rdx
    mov [swift_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

global void_frontend_swift_lower_expr
void_frontend_swift_lower_expr:
    cmp qword [swift_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [swift_frontend_last_source_ptr], rcx
    mov [swift_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
