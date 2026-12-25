%ifndef VOID_A64_NEON_INC
%define VOID_A64_NEON_INC
%include "compiler/state/arm64/encoder.inc"
; 128-bit Advanced SIMD vector encodings. size=0/1/2/3 for B/H/S/D.
; V register numbers 0..31 (independent of integer X register bank).
%macro A64_VADD 4
    A64_CHECK_UIMM %4,2
    A64_RRR (0x4e208400 | ((%4)<<22)),%1,%2,%3
%endmacro
%macro A64_VSUB 4
    A64_CHECK_UIMM %4,2
    A64_RRR (0x6e208400 | ((%4)<<22)),%1,%2,%3
%endmacro
%macro A64_VMUL 4
    A64_CHECK_UIMM %4,2
    %if %4 = 3
        %error Vector integer MUL does not support 64-bit elements
    %endif
    A64_RRR (0x4e209c00 | ((%4)<<22)),%1,%2,%3
%endmacro
%macro A64_VAND 3
    A64_RRR 0x4e201c00,%1,%2,%3
%endmacro
%macro A64_VORR 3
    A64_RRR 0x4ea01c00,%1,%2,%3
%endmacro
%macro A64_VEOR 3
    A64_RRR 0x6e201c00,%1,%2,%3
%endmacro
%macro A64_VADDP 4
    A64_CHECK_UIMM %4,2
    A64_RRR (0x4e20bc00 | ((%4)<<22)),%1,%2,%3
%endmacro
%macro A64_LDRQ 3
    A64_MEM 0x3dc00000,%1,%2,%3,16
%endmacro
%macro A64_STRQ 3
    A64_MEM 0x3d800000,%1,%2,%3,16
%endmacro
; UMOV Xd,Vn.D[lane]. XZR is accepted as a discard destination.
%macro A64_UMOV_D 3
    A64_CHECK_REG %1
    A64_CHECK_REG %2
    A64_CHECK_UIMM %3,1
    A64_WORD (0x4e083c00 | ((%3)<<20) | ((%2)<<5) | (%1))
%endmacro

; 128-bit unsigned min/max: element size B/H/S only.
%macro A64_VUMIN 4
    A64_CHECK_UIMM %4,2
    %if %4 = 3
        %error Vector UMIN does not support 64-bit elements
    %endif
    A64_RRR (0x6e206c00 | ((%4)<<22)),%1,%2,%3
%endmacro
%macro A64_VUMAX 4
    A64_CHECK_UIMM %4,2
    %if %4 = 3
        %error Vector UMAX does not support 64-bit elements
    %endif
    A64_RRR (0x6e206400 | ((%4)<<22)),%1,%2,%3
%endmacro
%macro A64_VUMINMAXV_S 3
    A64_CHECK_REG %1
    A64_CHECK_REG %2
    A64_CHECK_UIMM %3,1 ; 0=min, 1=max
    A64_WORD ((0x6eb1a800 ^ ((%3)<<16)) | ((%2)<<5) | (%1))
%endmacro
%macro A64_VMOVI_B 2
    A64_CHECK_REG %1
    A64_CHECK_UIMM %2,8
    A64_WORD (0x4f00e400 | (((%2)&0xe0)<<11) | (((%2)&0x1f)<<5) | (%1))
%endmacro
%macro A64_UMOV_S 3
    A64_CHECK_REG %1
    A64_CHECK_REG %2
    A64_CHECK_UIMM %3,2
    A64_WORD (0x0e043c00 | ((%3)<<19) | ((%2)<<5) | (%1))
%endmacro

%ifndef VOID_A64_NEON_STATIC_ONLY
; Include emitter.inc before this module. Dynamic System V host routines.
; rdi=context, esi=Vd, edx=Vn, ecx=Vm, r8d=operation base.
; Allow only the actual supported encodings, not arbitrary instruction words.
a64_emit_neon_rrr:
    mov eax,r8d
    cmp eax,0x4e201c00
    je .emit
    cmp eax,0x4ea01c00
    je .emit
    cmp eax,0x6e201c00
    je .emit
    and eax,0xff3fffff
    cmp eax,0x4e208400
    je .emit
    cmp eax,0x6e208400
    je .emit
    cmp eax,0x4e20bc00
    je .emit
    cmp eax,0x4e209c00
    je .sized_no_d
    cmp eax,0x6e206c00
    je .sized_no_d
    cmp eax,0x6e206400
    jne .bad
.sized_no_d:
    mov eax,r8d
    and eax,0x00c00000
    cmp eax,0x00c00000
    je .bad
.emit:
    jmp a64_emit_rrr
.bad:
    mov eax,-1
    ret

; rdi=context, esi=Vt, edx=Xn/SP, rcx=byte offset, r8d=opcode.
; Q-register unsigned scaled immediate load/store.
a64_emit_neon_mem:
    cmp esi,31
    ja .bad
    cmp edx,31
    ja .bad
    test rcx,15
    jnz .bad
    cmp rcx,65520
    ja .bad
    cmp r8d,0x3dc00000
    je .emit
    cmp r8d,0x3d800000
    jne .bad
.emit:
    shr ecx,4
    shl ecx,10
    shl edx,5
    or esi,edx
    or esi,ecx
    or esi,r8d
    jmp a64_emit_word
.bad:
    mov eax,-1
    ret

; rdi=context, esi=Xd, edx=Vn, ecx=lane (0 or 1).
a64_emit_neon_umov_d:
    cmp esi,31
    ja .bad
    cmp edx,31
    ja .bad
    cmp ecx,1
    ja .bad
    shl edx,5
    shl ecx,20
    or esi,edx
    or esi,ecx
    or esi,0x4e083c00
    jmp a64_emit_word
.bad:
    mov eax,-1
    ret

; Specialized vectorization of contiguous unsigned 64-bit wrapping SUM.
; AAPCS64 leaf function: x0=base, x1=count, returns x0=sum modulo 2^64.
; Safe for 0 (including null base) and odd counts; no speculative over-read.
; Call only for plain contiguous cells, not volatile or checked arithmetic.
; The template has only local relative branches, so position-independent.
; rdi=context; emits whole code or leaves length and buffer unchanged.
a64_emit_neon_sum_u64:
    mov rax,[rdi+AE_LEN]
    test al,3
    jnz .bad
    mov rcx,[rdi+AE_CAP]
    sub rcx,rax
    jc .bad
    cmp rcx,.end-.template
    jb .bad
    mov r8,rdi
    mov rdi,[r8+AE_BUF]
    test rdi,rdi
    jz .bad
    add rdi,rax
    lea rsi,[rel .template]
    mov ecx,.end-.template
    cld
    rep movsb
    add qword [r8+AE_LEN],.end-.template
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret
.template:
    A64_VEOR 1,1,1
    A64_CMPI 1,2
    A64_BCOND A64_LO,28
    A64_LDRQ 0,0,0
    A64_ADDI 0,0,16
    A64_VADD 1,1,0,3
    A64_SUBI 1,1,2
    A64_CMPI 1,2
    A64_BCOND A64_HS,-20
    A64_VADDP 1,1,1,3
    A64_UMOV_D 2,1,0
    A64_CMPI 1,0
    A64_BCOND A64_EQ,12
    A64_LDR64 3,0,0
    A64_ADD 2,2,3
    A64_MOV 0,2
    A64_RET
.end:
; Emit unsigned U32 reduction leaf functions. ABI x0=base, x1=count,
; w0=result, including identities UINT32_MAX (min) or 0 (max) if count=0.
; Nonvolatile ordinary contiguous cells; unaligned base allowed by normal A64
; loads. Each vector reads four cells, then a scalar tail reads only remaining
; 1..3 cells. No external calls or relocations.
%macro NEON_REDUCE_U32_EMITTER 2
%1:
    mov rax,[rdi+AE_LEN]
    test al,3
    jnz .bad
    mov rcx,[rdi+AE_CAP]
    sub rcx,rax
    jc .bad
    cmp rcx,.end-.template
    jb .bad
    mov r8,rdi
    mov rdi,[r8+AE_BUF]
    test rdi,rdi
    jz .bad
    add rdi,rax
    lea rsi,[rel .template]
    mov ecx,.end-.template
    cld
    rep movsb
    add qword [r8+AE_LEN],.end-.template
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret
.template:
    %if %2 = 0
        A64_VMOVI_B 1,255 ; UINT32_MAX in each lane
    %else
        A64_VMOVI_B 1,0
    %endif
    A64_CMPI 1,4
    A64_BCOND A64_LO,28
    A64_LDRQ 0,0,0
    A64_ADDI 0,0,16
    %if %2 = 0
        A64_VUMIN 1,1,0,2
    %else
        A64_VUMAX 1,1,0,2
    %endif
    A64_SUBI 1,1,4
    A64_CMPI 1,4
    A64_BCOND A64_HS,-20
    A64_VUMINMAXV_S 1,1,%2
    A64_UMOV_S 2,1,0
    A64_CMPI 1,0
    A64_BCOND A64_EQ,28
    A64_LDR32 3,0,0
    A64_ADDI 0,0,4
    A64_WORD 0x6b03005f ; cmp w2,w3
    %if %2 = 0
        A64_WORD 0x1a839042 ; csel w2,w2,w3,ls
    %else
        A64_WORD 0x1a832042 ; csel w2,w2,w3,hs
    %endif
    A64_WORD 0xf1000421 ; subs x1,x1,#1
    A64_BCOND A64_NE,-20
    A64_WORD 0x2a0203e0 ; mov w0,w2
    A64_RET
.end:
%endmacro
NEON_REDUCE_U32_EMITTER a64_emit_neon_min_u32,0
NEON_REDUCE_U32_EMITTER a64_emit_neon_max_u32,1
%endif ; dynamic host routines
%endif
