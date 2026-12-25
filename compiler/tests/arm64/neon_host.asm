BITS 64
default rel
section .text
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/neon.inc"
%ifidn __OUTPUT_FORMAT__,macho64
global _main
extern _write
%define WRITE _write
_main:
%else
global main
extern write
%define WRITE write
main:
%endif
    sub rsp,8
    lea rdi,[ctx]
    mov esi,31
    mov edx,7
    mov ecx,17
    mov r8d,0x4ea08400 ; add v31.4s,v7.4s,v17.4s
    call a64_emit_neon_rrr
    test eax,eax
    jnz .bad
    lea rdi,[ctx]
    mov esi,0
    mov edx,1
    mov ecx,2
    mov r8d,0x4ee09c00 ; invalid integer 2D MUL
    call a64_emit_neon_rrr
    cmp eax,-1
    jne .bad
    cmp qword [ctx+AE_LEN],4
    jne .bad
    lea rdi,[ctx]
    mov esi,9
    mov edx,31
    mov ecx,65520
    mov r8d,0x3dc00000
    call a64_emit_neon_mem
    test eax,eax
    jnz .bad
    lea rdi,[ctx]
    mov esi,9
    mov edx,31
    mov ecx,15
    mov r8d,0x3dc00000
    call a64_emit_neon_mem
    cmp eax,-1
    jne .bad
    lea rdi,[ctx]
    mov esi,30
    mov edx,31
    mov ecx,1
    call a64_emit_neon_umov_d
    test eax,eax
    jnz .bad
    cmp qword [ctx+AE_LEN],12
    jne .bad
    mov qword [ctx+AE_CAP],67
    lea rdi,[ctx]
    call a64_emit_neon_sum_u64
    cmp eax,-1
    jne .bad
    cmp qword [ctx+AE_LEN],12
    jne .bad
    mov qword [ctx+AE_CAP],128
    lea rdi,[ctx]
    call a64_emit_neon_sum_u64
    test eax,eax
    jnz .bad
    cmp qword [ctx+AE_LEN],80
    jne .bad
    mov edi,1
    lea rsi,[code]
    mov rdx,[ctx+AE_LEN]
    call WRITE
    cmp rax,[ctx+AE_LEN]
    jne .bad
    xor eax,eax
    jmp .exit
.bad:
    mov eax,1
.exit:
    add rsp,8
    ret
section .data
align 8
ctx: dq code,128,0,0,0,0,0,0,0
section .bss
align 8
code: resb 128
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
