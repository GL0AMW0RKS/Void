BITS 64
default rel
section .text
%include "compiler/state/arm64/abi_layout.inc"
%ifidn __OUTPUT_FORMAT__,macho64
global _main
_main:
%else
global main
main:
%endif
    sub rsp,8
%macro RESET 0
    mov qword [rel ctx],0
    mov qword [rel ctx+8],0
    mov qword [rel ctx+16],0
%endmacro
%macro EXPECT 4
    cmp dword [rel loc],%1
    jne .bad
    cmp dword [rel loc+4],%2
    jne .bad
    cmp dword [rel loc+8],%3
    jne .bad
    cmp dword [rel loc+12],%4
    jne .bad
%endmacro
%macro ARG 6
    lea rdi,[rel ctx]
    lea rsi,[rel %1]
    mov edx,%2
    lea rcx,[rel loc]
    call a64_abi_classify_arg
    test eax,eax
    jnz .bad
    EXPECT %3,%4,%5,%6
%endmacro
%macro RET 5
    lea rdi,[rel %1]
    lea rsi,[rel loc]
    call a64_abi_classify_return
    test eax,eax
    jnz .bad
    EXPECT %2,%3,%4,%5
%endmacro
    ; Separate banks, packed stack on Apple.
    RESET
    %assign idx 0
    %rep 8
        ARG gp64,ALA_DARWIN,ALA_LOC_GP,idx,1,0
        ARG fp32,ALA_DARWIN,ALA_LOC_FP,idx,1,0
        %assign idx idx+1
    %endrep
    ARG gp32,ALA_DARWIN,ALA_LOC_STACK,0,0,0
    ARG fp32,ALA_DARWIN,ALA_LOC_STACK,4,0,0
    ARG fp32,ALA_DARWIN,ALA_LOC_STACK,8,0,0
    ARG fp64,ALA_DARWIN,ALA_LOC_STACK,16,0,0
    cmp qword [rel ctx+16],24
    jne .bad
    RESET
    mov qword [rel ctx],8
    mov qword [rel ctx+8],8
    ARG gp32,ALA_ELF,ALA_LOC_STACK,0,0,0
    ARG fp32,ALA_ELF,ALA_LOC_STACK,8,0,0
    ARG fp32,ALA_ELF,ALA_LOC_STACK,16,0,0
    ARG fp64,ALA_ELF,ALA_LOC_STACK,24,0,0
    cmp qword [rel ctx+16],32
    jne .bad
    ; Homogeneous aggregate needs consecutive FP slots, otherwise spill all.
    RESET
    ARG hfa4,ALA_ELF,ALA_LOC_FP,0,4,0
    ARG hfa2,ALA_ELF,ALA_LOC_FP,4,2,0
    ARG fp64,ALA_ELF,ALA_LOC_FP,6,1,0
    ARG hfa2,ALA_ELF,ALA_LOC_STACK,0,0,0
    ARG fp32,ALA_ELF,ALA_LOC_STACK,8,0,0
    ARG gp64,ALA_ELF,ALA_LOC_GP,0,1,0
    ; Base ABI aligns 16-byte GP aggregate register start to even.
    ARG agg16,ALA_ELF,ALA_LOC_GP,2,2,0
    ARG agg24,ALA_ELF,ALA_LOC_GP,4,1,1
    RESET
    ARG gp64,ALA_DARWIN,ALA_LOC_GP,0,1,0
    ARG agg16,ALA_DARWIN,ALA_LOC_GP,1,2,0
    mov qword [rel ctx],7
    ARG agg12,ALA_DARWIN,ALA_LOC_STACK,0,0,0
    ARG agg24,ALA_DARWIN,ALA_LOC_STACK,16,0,1
    ; Return register-bank mapping including hidden indirect result X8.
    RET gp32,ALA_LOC_GP,0,1,0
    RET fp32,ALA_LOC_FP,0,1,0
    RET hfa4,ALA_LOC_FP,0,4,0
    RET agg12,ALA_LOC_GP,0,2,0
    RET agg24,ALA_LOC_SRET,8,1,1
    ; Rejection must not mutate context or previous output.
    RESET
    mov qword [rel ctx],8
    mov qword [rel ctx+16],65536
    lea rdi,[rel ctx]
    lea rsi,[rel gp32]
    mov edx,ALA_ELF
    lea rcx,[rel loc]
    call a64_abi_classify_arg
    cmp eax,-1
    jne .bad
    cmp qword [rel ctx+16],65536
    jne .bad
    EXPECT ALA_LOC_SRET,8,1,1
    lea rdi,[rel invalid]
    lea rsi,[rel loc]
    call a64_abi_classify_return
    cmp eax,-1
    jne .bad
    EXPECT ALA_LOC_SRET,8,1,1
    xor eax,eax
    add rsp,8
    ret
.bad:
    mov eax,1
    add rsp,8
    ret
section .data
gp64: dd ALA_GP,8,8,0
gp32: dd ALA_GP,4,4,0
fp32: dd ALA_F32,4,4,0
fp64: dd ALA_F64,8,8,0
hfa2: dd ALA_HFA,8,4,2
hfa4: dd ALA_HFA,32,8,4
agg12: dd ALA_AGG,12,4,0
agg16: dd ALA_AGG,16,16,0
agg24: dd ALA_AGG,24,8,0
invalid: dd ALA_HFA,12,4,5
section .bss
align 8
ctx: resb ALA_CONTEXT_SIZE
loc: resb ALA_LOCATION_SIZE
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
