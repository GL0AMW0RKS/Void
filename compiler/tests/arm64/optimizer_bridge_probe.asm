; Test-only VSI probe: ensure the actual source frontend's binary records
; are accepted and reduced by the optimizer, rather than relying on the
; production driver's valid-IR fallback to unoptimized emission.
BITS 64
default rel
section .text
%include "compiler/state/ir/optimizer.inc"
%ifidn __OUTPUT_FORMAT__,macho64
global _main
extern _read,_write
%define READ _read
%define WRITE _write
_main:
%else
global main
extern read,write
%define READ read
%define WRITE write
main:
%endif
    sub rsp,8
    lea rsi,[header]
    mov edx,32
    call read_exact
    test eax,eax
    jnz .bad
    mov rax,0x3152493436495356 ; VSI64IR1
    cmp [header],rax
    jne .bad
    mov rax,[header+8]
    cmp rax,4096
    ja .bad
    cmp rax,2
    jb .bad
    mov [ctx+SI_COUNT],rax
    mov [counts],rax
    mov rax,[header+16]
    cmp rax,64
    ja .bad
    mov [ctx+SI_REGS],rax
    mov rax,[header+24]
    cmp rax,SI_MAX_BLOCKS
    ja .bad
    test rax,rax
    jz .bad
    mov [ctx+SI_BLOCKS],rax
    lea rsi,[records]
    mov rdx,[ctx+SI_COUNT]
    shl rdx,5
    call read_exact
    test eax,eax
    jnz .bad
    lea rdi,[ctx]
    lea rsi,[scratch]
    mov edx,SI_OPT_MAX_WORKSPACE
    call si_optimize
    test eax,eax
    jnz .bad
    mov rax,[ctx+SI_COUNT]
    mov [counts+8],rax
    mov edi,1
    lea rsi,[counts]
    mov edx,16
    call WRITE
    cmp rax,16
    jne .bad
    xor eax,eax
    jmp .done
.bad:
    mov eax,1
.done:
    add rsp,8
    ret
read_exact:
    push r12
    push r13
    push r14
    mov r12,rsi
    mov r13,rdx
.loop:
    test r13,r13
    jz .done
    xor edi,edi
    mov rsi,r12
    mov rdx,r13
    call READ
    test rax,rax
    jle .bad
    cmp rax,r13
    ja .bad
    add r12,rax
    sub r13,rax
    jmp .loop
.done:
    xor eax,eax
    jmp .exit
.bad:
    mov eax,-1
.exit:
    pop r14
    pop r13
    pop r12
    ret
section .data
align 8
ctx: dq records,4096,0,0,0
section .bss
align 8
header: resb 32
counts: resq 2
records: resb 4096*SI_RECORD
scratch: resb SI_OPT_MAX_WORKSPACE
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
