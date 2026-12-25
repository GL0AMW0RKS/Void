%ifndef VOID_A64_REGISTER_ALLOC_INC
%define VOID_A64_REGISTER_ALLOC_INC
; rdi=successful liveness workspace, rsi=block count, rdx=reg count,
; rcx=64-byte output. Conservative block interference coloring.
; X12-X15 only; 255 means spill. No call-preserved registers used.
; Allocation plan only: selector must consume it before use in generated code.
a64_allocate_blocks:
    cmp rsi,SI_MAX_BLOCKS
    ja .bad
    cmp rdx,64
    ja .bad
    push rbx
    push r12
    push r13
    mov r12,rcx
    mov r13,rdx
    xor ebx,ebx
.reg:
    cmp rbx,r13
    jae .done
    xor r8d,r8d
    xor r9d,r9d
.block:
    cmp r9,rsi
    jae .color
    imul rax,r9,SL_STRIDE
    mov r10,[rdi+rax+SL_USE]
    or r10,[rdi+rax+SL_DEF]
    or r10,[rdi+rax+SL_IN]
    or r10,[rdi+rax+SL_OUT]
    bt r10,rbx
    jnc .next
    or r8,r10
.next:
    inc r9
    jmp .block
.color:
    xor r10d,r10d
    xor r9d,r9d
.prior:
    cmp r9,rbx
    jae .choose
    bt r8,r9
    jnc .advance
    movzx eax,byte [r12+r9]
    cmp eax,255
    je .advance
    sub eax,12
    bts r10d,eax
.advance:
    inc r9
    jmp .prior
.choose:
    not r10d
    and r10d,15
    mov eax,255
    jz .save
    bsf eax,r10d
    add eax,12
.save:
    mov [r12+rbx],al
    inc rbx
    jmp .reg
.done:
    xor eax,eax
    pop r13
    pop r12
    pop rbx
    ret
.bad:
    mov eax,-1
    ret
%endif
