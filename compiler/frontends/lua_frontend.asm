; Void Frontend Shell: lua (x64 Assembly)
; Lowers the lua language subset into unified Void IR.

bits 64
default rel

section .data
    lua_frontend_initialized dq 0
    lua_frontend_last_source_ptr dq 0
    lua_frontend_last_source_len dq 0
    lua_frontend_last_module_name dq 0

section .text

global void_frontend_lua_init
void_frontend_lua_init:
    mov qword [lua_frontend_initialized], 1
    mov qword [lua_frontend_last_source_ptr], 0
    mov qword [lua_frontend_last_source_len], 0
    mov qword [lua_frontend_last_module_name], 0
    mov rax, 1
    ret

global void_frontend_lua_is_ready
void_frontend_lua_is_ready:
    mov rax, [lua_frontend_initialized]
    ret

; RCX = module name pointer, RDX = source pointer, R8 = source length
; Returns 1 on accepted lowering request.
global void_frontend_lua_lower_module
void_frontend_lua_lower_module:
    cmp qword [lua_frontend_initialized], 0
    je .error
    test rdx, rdx
    jz .error
    mov [lua_frontend_last_module_name], rcx
    mov [lua_frontend_last_source_ptr], rdx
    mov [lua_frontend_last_source_len], r8
    mov rax, 1
    ret

.error:
    xor rax, rax
    ret

; RCX = expression source pointer, RDX = expression source length
; Returns 1 on accepted lowering request.
global void_frontend_lua_lower_expr
void_frontend_lua_lower_expr:
    cmp qword [lua_frontend_initialized], 0
    je .error_expr
    test rcx, rcx
    jz .error_expr
    mov [lua_frontend_last_source_ptr], rcx
    mov [lua_frontend_last_source_len], rdx
    mov rax, 1
    ret

.error_expr:
    xor rax, rax
    ret
