%ifndef VOID_A64_OPERANDS_INC
%define VOID_A64_OPERANDS_INC
; System V host ABI. Include after emitter.inc.
; rdi=context, esi=Rd, edx=Rn, ecx=imm12, r8d=opcode.
a64_emit_addsub_imm:
    cmp esi,31
    ja .bad
    cmp edx,31
    ja .bad
    cmp ecx,4095
    ja .bad
    cmp r8d,0x91000000
    je .encode
    cmp r8d,0xd1000000
    jne .bad
.encode:
    shl edx,5
    shl ecx,10
    or esi,edx
    or esi,ecx
    or esi,r8d
    jmp a64_emit_word
.bad:
    mov eax,-1
    ret
; rdi=context, esi=Rt, edx=Rn, rcx=byte offset, r8d=opcode.
; Unsigned scaled load/store, 8/16/32/64-bit integer widths.
a64_emit_mem:
    cmp esi,31
    ja .bad
    cmp edx,31
    ja .bad
    mov eax,r8d
    and eax,0x3fffffff
    cmp eax,0x39000000
    je .scale
    cmp eax,0x39400000
    jne .bad
.scale:
    mov r9d,r8d
    shr r9d,30
    mov rax,rcx
    mov r10,rcx
    mov ecx,r9d
    shr r10,cl
    cmp r10,4095
    ja .bad
    mov r11,r10
    shl r11,cl
    cmp r11,rax
    jne .bad
    jmp .encode
.encode:
    shl edx,5
    shl r10d,10
    or esi,edx
    or esi,r10d
    or esi,r8d
    jmp a64_emit_word
.bad:
    mov eax,-1
    ret
%endif
