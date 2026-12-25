BITS 64
default rel
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/state/arm64/cfg_select.inc"
%ifidn __OUTPUT_FORMAT__,macho64
global _main
extern _strtoull,_write
%define STRTOULL _strtoull
%define WRITE _write
_main:
%else
global main
extern strtoull,write
%define STRTOULL strtoull
%define WRITE write
main:
%endif
    sub rsp,8
    cmp edi,2
    jne .bad
    mov rdi,[rsi+8]
    xor esi,esi
    mov edx,10
    call STRTOULL
    mov [records+SI_RECORD+8],rax
    lea rdi,[ir]
    lea rsi,[emitter]
    lea rdx,[scratch]
    mov ecx,6
    call si_compile_cfg
    test eax,eax
    jnz .bad
    mov edi,1
    lea rsi,[code]
    mov rdx,[emitter+AE_LEN]
    call WRITE
    cmp rax,[emitter+AE_LEN]
    jne .bad
    xor eax,eax
    jmp .done
.bad:
    mov eax,1
.done:
    add rsp,8
    ret
section .data
align 8
ir: dq records,11,11,3,3
emitter: dq code,1024,0,labels,3,0,fixes,16,0
%macro REC 5
dd %1,%2
dq %3,%4,%5
%endmacro
records:
REC SI_BLOCK,0,0,0,0
REC SI_CONST,0,0,0,0
REC SI_CONST,1,1,0,0
REC SI_CONST,2,0,0,0
REC SI_BRANCH,0,0,1,2
REC SI_BLOCK,0,1,0,0
REC SI_ADD,2,2,0,0
REC SI_SUB,0,0,1,0
REC SI_BRANCH,0,0,1,2
REC SI_BLOCK,0,2,0,0
REC SI_RETURN,0,2,0,0
section .bss
align 8
code: resd 256
labels: resq 3
fixes: resq 48
scratch: resb 6
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
