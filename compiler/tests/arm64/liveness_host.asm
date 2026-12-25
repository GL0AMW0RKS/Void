BITS 64
default rel
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/ir/liveness.inc"
%include "compiler/state/arm64/register_alloc.inc"
%ifidn __OUTPUT_FORMAT__,macho64
global _main
_main:
%else
global main
main:
%endif
    sub rsp,8
    lea rdi,[ctx]
    lea rsi,[work]
    mov edx,144
    call si_liveness
    test eax,eax
    jnz .fail
    cmp qword [work+48+SL_IN],3
    jne .fail
    cmp qword [work+48+SL_OUT],3
    jne .fail
    cmp qword [work+96+SL_IN],2
    jne .fail
    lea rdi,[work]
    mov esi,3
    mov edx,2
    lea rcx,[colors]
    call a64_allocate_blocks
    test eax,eax
    jnz .fail
    cmp byte [colors],12
    jne .fail
    cmp byte [colors+1],13
    jne .fail
    xor eax,eax
    jmp .exit
.fail:
    mov eax,1
.exit:
    add rsp,8
    ret
section .data
align 8
ctx: dq records,9,9,2,3
%macro REC 5
 dd %1,%2
 dq %3,%4,%5
%endmacro
records:
 REC SI_BLOCK,0,0,0,0
 REC SI_CONST,0,3,0,0
 REC SI_CONST,1,1,0,0
 REC SI_JUMP,0,1,0,0
 REC SI_BLOCK,0,1,0,0
 REC SI_SUB,0,0,1,0
 REC SI_BRANCH,0,0,1,2
 REC SI_BLOCK,0,2,0,0
 REC SI_RETURN,0,1,0,0
section .bss
align 8
work: resb 144
colors: resb 64
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
