; Void IR Core (x64 Assembly)
; Unified intermediate representation shared by all language frontends.

bits 64
default rel

global void_ir_node_stride
global void_ir_max_nodes
global void_ir_node_count
global void_ir_entry_node
global void_ir_reset
global void_ir_get_node_count
global void_ir_get_entry
global void_ir_set_entry
global void_ir_get_node_ptr
global void_ir_emit_const_int
global void_ir_emit_const_string
global void_ir_emit_binary
global void_ir_emit_call
global void_ir_emit_branch
global void_ir_emit_loop
global void_ir_emit_return

section .data
    VOID_IR_OP_CONST_INT dq 1
    VOID_IR_OP_CONST_STRING dq 2
    VOID_IR_OP_BINARY dq 3
    VOID_IR_OP_CALL dq 4
    VOID_IR_OP_BRANCH dq 5
    VOID_IR_OP_LOOP dq 6
    VOID_IR_OP_RETURN dq 7

    void_ir_node_stride dq 48
    void_ir_max_nodes dq 4096
    void_ir_node_count dq 0
    void_ir_entry_node dq -1

section .bss
    void_ir_nodes resq 4096 * 6

section .text

void_ir_reset:
    mov qword [void_ir_node_count], 0
    mov qword [void_ir_entry_node], -1
    mov rax, 1
    ret

void_ir_get_node_count:
    mov rax, [void_ir_node_count]
    ret

void_ir_get_entry:
    mov rax, [void_ir_entry_node]
    ret

; RCX = entry node index
void_ir_set_entry:
    mov [void_ir_entry_node], rcx
    mov rax, 1
    ret

; RCX = node index
; Returns node pointer in RAX or 0 if out of range.
void_ir_get_node_ptr:
    cmp rcx, [void_ir_node_count]
    jae .error
    mov rax, rcx
    imul rax, 48
    lea rax, [void_ir_nodes + rax]
    ret

.error:
    xor rax, rax
    ret

; Internal helper
; RCX = opcode, RDX/R8/R9 = payload, [rsp+40] = payload3, [rsp+48] = payload4
; Returns node index in RAX or -1 on failure.
void_ir_emit_node:
    push rbx
    mov rax, [void_ir_node_count]
    cmp rax, [void_ir_max_nodes]
    jae .full

    mov rbx, rax
    imul rbx, 48
    lea r10, [void_ir_nodes + rbx]
    mov [r10+0], rcx
    mov [r10+8], rdx
    mov [r10+16], r8
    mov [r10+24], r9
    mov r11, [rsp+48]
    mov [r10+32], r11
    mov r11, [rsp+56]
    mov [r10+40], r11
    inc qword [void_ir_node_count]
    mov rax, [void_ir_node_count]
    dec rax
    pop rbx
    ret

.full:
    mov rax, -1
    pop rbx
    ret

; RCX = integer value
void_ir_emit_const_int:
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp+8], 0
    mov rdx, rcx
    mov rcx, [VOID_IR_OP_CONST_INT]
    xor r8, r8
    xor r9, r9
    call void_ir_emit_node
    add rsp, 16
    ret

; RCX = string pointer, RDX = string length
void_ir_emit_const_string:
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp+8], 0
    mov r8, rdx
    mov rdx, rcx
    mov rcx, [VOID_IR_OP_CONST_STRING]
    xor r9, r9
    call void_ir_emit_node
    add rsp, 16
    ret

; RCX = binary operator id, RDX = lhs node, R8 = rhs node
void_ir_emit_binary:
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp+8], 0
    mov r9, r8
    mov r8, rdx
    mov rdx, rcx
    mov rcx, [VOID_IR_OP_BINARY]
    call void_ir_emit_node
    add rsp, 16
    ret

; RCX = callee symbol ptr, RDX = first arg node, R8 = arg count
void_ir_emit_call:
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp+8], 0
    mov r9, r8
    mov r8, rdx
    mov rdx, rcx
    mov rcx, [VOID_IR_OP_CALL]
    call void_ir_emit_node
    add rsp, 16
    ret

; RCX = condition node, RDX = true target, R8 = false target
void_ir_emit_branch:
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp+8], 0
    mov r9, r8
    mov r8, rdx
    mov rdx, rcx
    mov rcx, [VOID_IR_OP_BRANCH]
    call void_ir_emit_node
    add rsp, 16
    ret

; RCX = condition node, RDX = body node, R8 = continue target
void_ir_emit_loop:
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp+8], 0
    mov r9, r8
    mov r8, rdx
    mov rdx, rcx
    mov rcx, [VOID_IR_OP_LOOP]
    call void_ir_emit_node
    add rsp, 16
    ret

; RCX = value node
void_ir_emit_return:
    sub rsp, 16
    mov qword [rsp], 0
    mov qword [rsp+8], 0
    mov rdx, rcx
    mov rcx, [VOID_IR_OP_RETURN]
    xor r8, r8
    xor r9, r9
    call void_ir_emit_node
    add rsp, 16
    ret
