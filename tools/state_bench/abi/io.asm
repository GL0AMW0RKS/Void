; x86-64 bootstrap I/O for the standalone .vstate adapter.
; stdin -> validated output buffer -> stdout. argv[1] selects a/s/h.
bits 64
default rel
%ifidn __OUTPUT_FORMAT__,macho64
%define SYS_READ 0x2000003
%define SYS_WRITE 0x2000004
%define SYS_EXIT 0x2000001
%else
%define SYS_READ 0
%define SYS_WRITE 1
%define SYS_EXIT 60
%endif
section .data
arm: incbin "tools/state_bench/abi/plan.s.in"
db 0
win: incbin "tools/state_bench/abi/plan.asm.in"
db 0
hdr: incbin "tools/state_bench/abi/plan.hpp.in"
db 0
invert_arm: db "mvn w5, w5",0
invert_win: db "not eax",0
keywords: db "state",0,"query",0,"min",0,"max",0,"by",0,"tie",0,"tick",0
section .bss
source: resb 65537
output: resb 262144
alignb 8
cells: resq 1024
outlen: resq 1
pattern: resq 1
inversion: resq 1
section .text
global main, raw, cell, savecell, patternbyte, emitbyte, failplan, keyword, inverse
extern compileplan
main:
    cmp edi,2
    jne failplan
    mov rax,[rsi+8]
    movzx ecx,byte [rax]
    lea rax,[arm]
    lea rdx,[invert_arm]
    cmp cl,'a'
    je .select
    lea rax,[win]
    lea rdx,[invert_win]
    cmp cl,'s'
    je .select
    cmp cl,'h'
    jne failplan
    lea rax,[hdr]
.select:
    mov [pattern],rax
    mov [inversion],rdx
    lea rsi,[source]
    mov edx,65536
.read:
    xor edi,edi
    mov eax,SYS_READ
    push rdx
    syscall
    pop rdx
%ifdef VOID_DARWIN
    jc failplan
%endif
    test rax,rax
    js failplan
    jz .ready
    mov rdi,rsi
    mov rcx,rax
    push rax
    xor eax,eax
    repne scasb
    pop rax
    je failplan
    add rsi,rax
    sub rdx,rax
    jnz .read
    jmp failplan
.ready:
    sub rsp,8
    call compileplan
    add rsp,8
    lea rsi,[output]
    mov rdx,[outlen]
.write:
    mov edi,1
    mov eax,SYS_WRITE
    push rdx
    syscall
    pop rdx
%ifdef VOID_DARWIN
    jc failplan
%endif
    test rax,rax
    jle failplan
    add rsi,rax
    sub rdx,rax
    jnz .write
    xor eax,eax
    ret
failplan:
    mov edi,2
    mov eax,SYS_EXIT
    push rdx
    syscall
    pop rdx
    ud2
raw:
    cmp rdi,65536
    ja failplan
    lea rax,[source]
    movzx eax,byte [rax+rdi]
    ret
cell:
    cmp rdi,1024
    jae failplan
    lea rax,[cells]
    mov rax,[rax+rdi*8]
    ret
savecell:
    cmp rdi,1024
    jae failplan
    lea rax,[cells]
    mov [rax+rdi*8],rsi
    ret
patternbyte:
    mov rax,[pattern]
    movzx eax,byte [rax+rdi]
    ret
inverse:
    mov rax,[inversion]
    movzx eax,byte [rax+rdi]
    ret
emitbyte:
    mov rcx,[outlen]
    cmp rcx,262144
    jae failplan
    lea rax,[output]
    mov [rax+rcx],dil
    inc qword [outlen]
    ret
keyword:
    lea rax,[keywords]
    movzx eax,byte [rax+rdi]
    ret
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
