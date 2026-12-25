BITS 64
default rel
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/state/ir/liveness.inc"
%include "compiler/state/arm64/register_alloc.inc"
%include "compiler/state/arm64/allocated_select.inc"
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
    lea rsi,[emitter]
    lea rdx,[work]
    mov ecx,3392
    call si_compile_allocated_cfg
    test eax,eax
    jnz .bad
    cmp byte [work+128+4],255
    jne .bad
    cmp byte [work+128],12
    jne .bad
    mov edi,1
    lea rsi,[code]
    mov rdx,[emitter+AE_LEN]
    call WRITE
    cmp rax,[emitter+AE_LEN]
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
ctx: dq records,12,12,6,1
emitter: dq code,4096,0,labels,1,0,fix,16,0
%macro REC 5
 dd %1,%2
 dq %3,%4,%5
%endmacro
records:
 REC SI_BLOCK,0,0,0,0
 REC SI_CONST,0,1,0,0
 REC SI_CONST,1,2,0,0
 REC SI_CONST,2,3,0,0
 REC SI_CONST,3,4,0,0
 REC SI_CONST,4,5,0,0
 REC SI_CONST,5,6,0,0
 REC SI_ADD,0,0,1,0
 REC SI_ADD,0,0,2,0
 REC SI_ADD,0,0,3,0
 REC SI_ADD,0,0,4,0
 REC SI_RETURN,0,0,0,0
section .bss
align 8
work: resb 3392
code: resb 4096
labels: resq 1
fix: resb 384
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
