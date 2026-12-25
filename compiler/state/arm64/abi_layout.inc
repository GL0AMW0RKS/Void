%ifndef VOID_A64_ABI_LAYOUT_INC
%define VOID_A64_ABI_LAYOUT_INC
; Fixed-signature ABI planning, x86-64 SysV host. Independent of selector.
; ARM AAPCS64, Apple ARM64 fixed-argument stack packing variation.
; Explicit target choice; never infer ABI from compiler host.
; Caller supplies already checked C-compatible type shape, not source text.
; Fixed GP/FP scalars, ordinary aggregates, HFAs, 128-bit vectors/HVAs.
; No variadic classification here, scalable types, non-trivial C++ or over-alignment.
%define ALA_ELF 0
%define ALA_DARWIN 1
%define ALA_GP 1       ; scalar integer/pointer
%define ALA_F32 2
%define ALA_F64 3
%define ALA_AGG 4      ; non-HFA C aggregate
%define ALA_HFA 5      ; homogeneous F32/F64 aggregate, natural alignment
%define ALA_VECTOR 6   ; fixed 128-bit short vector
%define ALA_HVA 7      ; 1..4 homogeneous 128-bit vectors
; Type layout: u32 kind, bytes, alignment, homogeneous member count
%define ALA_TYPE_SIZE 16
; Argument state: u64 GP count, FP count, next stack byte
%define ALA_CONTEXT_SIZE 24
; Location: u32 bank, index or byte offset, register count, indirect copy
%define ALA_LOC_GP 1
%define ALA_LOC_FP 2
%define ALA_LOC_STACK 3
%define ALA_LOC_SRET 4  ; hidden X8 return buffer
%define ALA_LOCATION_SIZE 16

; Internal validation of type in RSI. On success EAX=kind, R8D=size,
; R9D=alignment, R10D=HFA count (0 except HFA).
; CF=1 on invalid input. No output touched.
ala_validate:
    mov eax,[rsi]
    mov r8d,[rsi+4]
    mov r9d,[rsi+8]
    mov r10d,[rsi+12]
    test r8d,r8d
    jz .bad
    cmp r8d,4096
    ja .bad
    test r9d,r9d
    jz .bad
    cmp r9d,16
    ja .bad
    lea r11d,[r9-1]
    test r9d,r11d
    jnz .bad
    test r8d,r11d
    jnz .bad
    cmp eax,ALA_HFA
    je .hfa
    cmp eax,ALA_HVA
    je .hva
    test r10d,r10d
    jnz .bad
    cmp eax,ALA_AGG
    je .ok
    cmp eax,ALA_VECTOR
    je .vector
    cmp r8d,r9d
    jne .bad
    cmp eax,ALA_GP
    je .gp
    cmp eax,ALA_F32
    je .f32
    cmp eax,ALA_F64
    jne .bad
    cmp r8d,8
    jne .bad
    jmp .ok
.vector:
    cmp r8d,16
    jne .bad
    cmp r9d,16
    jne .bad
    jmp .ok
.f32:
    cmp r8d,4
    jne .bad
    jmp .ok
.gp:
    cmp r8d,8
    ja .bad
    jmp .ok
.hva:
    test r10d,r10d
    jz .bad
    cmp r10d,4
    ja .bad
    cmp r9d,16
    jne .bad
    jmp .hfa_size
.hfa:
    test r10d,r10d
    jz .bad
    cmp r10d,4
    ja .bad
    cmp r9d,4
    je .hfa_size
    cmp r9d,8
    jne .bad
.hfa_size:
    mov r11d,r9d
    imul r11d,r10d
    cmp r11d,r8d
    jne .bad
.ok:
    clc
    ret
.bad:
    stc
    ret

; rdi=context (zero-init), rsi=type, edx=target, rcx=location.
; Return 0 or -1. On error state and result are unchanged.
; Max 64KiB stack argument area; a caller may impose smaller limits.
a64_abi_classify_arg:
    cmp edx,ALA_DARWIN
    ja .bad
    cmp qword [rdi],8
    ja .bad
    cmp qword [rdi+8],8
    ja .bad
    cmp qword [rdi+16],65536
    ja .bad
    call ala_validate
    jc .bad
    push rbx
    push r12
    push r13
    mov r12,rcx
    xor r13d,r13d ; indirect-copy flag
    cmp eax,ALA_F32
    je .fp_scalar
    cmp eax,ALA_F64
    je .fp_scalar
    cmp eax,ALA_VECTOR
    je .fp_scalar
    cmp eax,ALA_HFA
    je .fp
    cmp eax,ALA_HVA
    je .fp
    cmp eax,ALA_AGG
    jne .gp_scalar
    cmp r8d,16
    jbe .aggregate
    mov r13d,1 ; large non-HFA passed as pointer to caller copy
    mov r8d,8
    mov r9d,8
.gp_scalar:
    mov r10d,1
    jmp .gp
.aggregate:
    lea r10d,[r8+7]
    shr r10d,3
.gp:
    mov r11,[rdi]
    cmp r9d,16
    jne .gp_check
    cmp edx,ALA_DARWIN
    je .gp_check
    inc r11
    and r11,-2
.gp_check:
    lea rbx,[r11+r10]
    cmp rbx,8
    ja .gp_overflow
    mov [rdi],rbx
    mov dword [r12],ALA_LOC_GP
    jmp .register
.gp_overflow:
    mov ebx,0 ; exhausted bank is committed only after stack validation
    jmp .stack
.fp_scalar:
    mov r10d,1
.fp:
    mov r11,[rdi+8]
    lea rbx,[r11+r10]
    cmp rbx,8
    ja .fp_overflow
    mov [rdi+8],rbx
    mov dword [r12],ALA_LOC_FP
.register:
    mov [r12+4],r11d
    mov [r12+8],r10d
    mov [r12+12],r13d
    jmp .success
.fp_overflow:
    mov ebx,8 ; FP context field offset
.stack:
    ; Base AAPCS64 uses minimum 8-byte alignment/slot size. Apple
    ; fixed arguments occupy natural size with natural alignment.
    cmp edx,ALA_DARWIN
    je .stack_align
    cmp r9d,8
    jae .slot
    mov r9d,8
.slot:
    add r8d,7
    and r8d,-8
.stack_align:
    mov r11,[rdi+16]
    lea rax,[r11+r9-1]
    neg r9
    and rax,r9
    lea r10,[rax+r8]
    cmp r10,65536
    ja .pop_bad
    mov qword [rdi+rbx],8
    mov [rdi+16],r10
    mov dword [r12],ALA_LOC_STACK
    mov [r12+4],eax
    mov dword [r12+8],0
    mov [r12+12],r13d
.success:
    xor eax,eax
    jmp .exit
.pop_bad:
    mov eax,-1
.exit:
    pop r13
    pop r12
    pop rbx
    ret
.bad:
    mov eax,-1
    ret

; rdi=type, rsi=location; 0/-1.
; SRET location identifies hidden X8 result pointer, not a real value.
a64_abi_classify_return:
    mov rcx,rsi
    mov rsi,rdi
    call ala_validate
    jc .bad
    cmp eax,ALA_HFA
    je .fp
    cmp eax,ALA_HVA
    je .fp
    cmp eax,ALA_F32
    je .fp_scalar
    cmp eax,ALA_F64
    je .fp_scalar
    cmp eax,ALA_VECTOR
    je .fp_scalar
    cmp eax,ALA_AGG
    jne .gp_scalar
    cmp r8d,16
    ja .sret
    lea r10d,[r8+7]
    shr r10d,3
    jmp .gp
.gp_scalar:
    mov r10d,1
.gp:
    mov eax,ALA_LOC_GP
    jmp .register
.fp_scalar:
    mov r10d,1
.fp:
    mov eax,ALA_LOC_FP
.register:
    mov [rcx],eax
    mov dword [rcx+4],0
    mov [rcx+8],r10d
    mov dword [rcx+12],0
    xor eax,eax
    ret
.sret:
    mov dword [rcx],ALA_LOC_SRET
    mov dword [rcx+4],8
    mov dword [rcx+8],1
    mov dword [rcx+12],1
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret
%endif
