; A dedicated production entry point for position-independent A64 NEON kernels.
; Usage: neon-reduce-host sum-u64|min-u32|max-u32 > function.bin
BITS 64
default rel
section .text
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/neon.inc"
%ifidn __OUTPUT_FORMAT__,macho64
global _main
extern _write,_strcmp
%define WRITE _write
%define STRCMP _strcmp
_main:
%else
global main
extern write,strcmp
%define WRITE write
%define STRCMP strcmp
main:
%endif
    push rbx
    push r12
    push r13
    cmp edi,2
    jne .bad
    mov rbx,[rsi+8]
    mov rdi,rbx
    lea rsi,[sum_name]
    call STRCMP
    test eax,eax
    jz .sum
    mov rdi,rbx
    lea rsi,[min_name]
    call STRCMP
    test eax,eax
    jz .min
    mov rdi,rbx
    lea rsi,[max_name]
    call STRCMP
    test eax,eax
    jne .bad
    lea rdi,[ctx]
    call a64_emit_neon_max_u32
    jmp .check
.min:
    lea rdi,[ctx]
    call a64_emit_neon_min_u32
    jmp .check
.sum:
    lea rdi,[ctx]
    call a64_emit_neon_sum_u64
.check:
    test eax,eax
    jnz .bad
    lea r12,[code]
    mov r13,[rel ctx+AE_LEN]
.write:
    test r13,r13
    jz .done
    mov edi,1
    mov rsi,r12
    mov rdx,r13
    call WRITE
    test rax,rax
    jle .bad
    cmp rax,r13
    ja .bad
    sub r13,rax
    add r12,rax
    jmp .write
.done:
    xor eax,eax
    jmp .exit
.bad:
    mov eax,1
.exit:
    pop r13
    pop r12
    pop rbx
    ret
section .data
align 8
ctx: dq code,128,0,0,0,0,0,0,0
sum_name: db "sum-u64",0
min_name: db "min-u32",0
max_name: db "max-u32",0
section .bss
align 8
code: resb 128
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
