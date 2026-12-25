%ifndef VOID_A64_EMITTER_INC
%define VOID_A64_EMITTER_INC
; Host x86-64, System V ABI. All routines return 0 on success, -1 on error.
; Caller owns context, code buffer, label array and relocation array.
; No allocation, globals, or target-specific host calls.
%define AE_BUF 0
%define AE_CAP 8
%define AE_LEN 16
%define AE_LABELS 24
%define AE_LCAP 32
%define AE_LCOUNT 40
%define AE_FIX 48
%define AE_FCAP 56
%define AE_FCOUNT 64
%define AE_SIZE 72
%define AE_FIX_SIZE 24
%define AE_B 0
%define AE_BL 1
%define AE_COND 2
%define AE_EXTERNAL_CALL 3

; rdi=context, rsi=instruction word. Capacity in bytes.
a64_emit_word:
    mov rax,[rdi+AE_LEN]
    mov rcx,[rdi+AE_CAP]
    sub rcx,rax
    jc .bad
    cmp rcx,4
    jb .bad
    test al,3
    jnz .bad
    mov rcx,[rdi+AE_BUF]
    mov [rcx+rax],esi
    add qword [rdi+AE_LEN],4
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret

; rdi=context, esi=Rd, edx=Rn, ecx=Rm, r8d=opcode base.
; Dynamic register fields, not assembly-time macros.
a64_emit_rrr:
    cmp esi,31
    ja .bad
    cmp edx,31
    ja .bad
    cmp ecx,31
    ja .bad
    test r8d,0x001f03ff
    jnz .bad
    shl edx,5
    shl ecx,16
    or esi,edx
    or esi,ecx
    or esi,r8d
    jmp a64_emit_word
.bad:
    mov eax,-1
    ret

; rdi=context, esi=Rd, rdx=64-bit value.
; Emit MOVZ and three MOVK instructions; preflight entire sequence.
a64_emit_imm64:
    cmp esi,30
    ja .bad
    mov rax,[rdi+AE_CAP]
    sub rax,[rdi+AE_LEN]
    jc .bad
    cmp rax,16
    jb .bad
    mov rax,[rdi+AE_LEN]
    test al,3
    jnz .bad
    mov r8,[rdi+AE_BUF]
    add r8,rax
    xor ecx,ecx
.loop:
    movzx eax,dx
    shl eax,5
    or eax,esi
    mov r9d,ecx
    shl r9d,21
    or eax,r9d
    test ecx,ecx
    jnz .keep
    or eax,0xd2800000
    jmp .store
.keep:
    or eax,0xf2800000
.store:
    mov [r8+rcx*4],eax
    shr rdx,16
    inc ecx
    cmp ecx,4
    jb .loop
    add qword [rdi+AE_LEN],16
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret

; Allocate label: returns nonnegative label ID or -1 (64-bit).
a64_new_label:
    mov rax,[rdi+AE_LCOUNT]
    cmp rax,[rdi+AE_LCAP]
    jae .bad
    mov rcx,[rdi+AE_LABELS]
    mov qword [rcx+rax*8],-1
    inc qword [rdi+AE_LCOUNT]
    ret
.bad:
    mov rax,-1
    ret

; rdi=context, rsi=label ID. Reject duplicate definitions.
a64_bind_label:
    cmp rsi,[rdi+AE_LCOUNT]
    jae .bad
    mov rcx,[rdi+AE_LABELS]
    cmp qword [rcx+rsi*8],-1
    jne .bad
    mov rax,[rdi+AE_LEN]
    mov [rcx+rsi*8],rax
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret

; rdi=context, rsi=label ID, edx=kind, ecx=condition (0..13 for B.cond).
; Record a relocation and emit placeholder only after all checks.
a64_emit_branch:
    cmp rsi,[rdi+AE_LCOUNT]
    jae .bad
    cmp edx,AE_COND
    ja .bad
    cmp edx,AE_COND
    jne .uncond
    cmp ecx,13
    ja .bad
    or ecx,0x54000000
    jmp .ready
.uncond:
    mov ecx,0x14000000
    test edx,edx
    jz .ready
    mov ecx,0x94000000
.ready:
    mov rax,[rdi+AE_FCOUNT]
    cmp rax,[rdi+AE_FCAP]
    jae .bad
    mov r8,[rdi+AE_LEN]
    mov r9,[rdi+AE_CAP]
    sub r9,r8
    jc .bad
    cmp r9,4
    jb .bad
    test r8b,3
    jnz .bad
    imul rax,AE_FIX_SIZE
    add rax,[rdi+AE_FIX]
    mov [rax],r8
    mov [rax+8],rsi
    mov [rax+16],edx
    mov [rax+20],ecx
    mov rax,[rdi+AE_BUF]
    mov [rax+r8],ecx
    add qword [rdi+AE_LEN],4
    inc qword [rdi+AE_FCOUNT]
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret

; rdi=context, rsi=unsigned 32-bit external symbol ID.
; Emit BL with zero immediate and record unresolved symbolic relocation.
a64_emit_external_call:
    mov eax,esi
    cmp rax,rsi
    jne .bad
    mov rax,[rdi+AE_FCOUNT]
    cmp rax,[rdi+AE_FCAP]
    jae .bad
    mov r8,[rdi+AE_LEN]
    mov r9,[rdi+AE_CAP]
    sub r9,r8
    jc .bad
    cmp r9,4
    jb .bad
    test r8b,3
    jnz .bad
    imul rax,AE_FIX_SIZE
    add rax,[rdi+AE_FIX]
    mov [rax],r8
    mov [rax+8],rsi
    mov dword [rax+16],AE_EXTERNAL_CALL
    mov dword [rax+20],0x94000000
    mov rax,[rdi+AE_BUF]
    mov dword [rax+r8],0x94000000
    add qword [rdi+AE_LEN],4
    inc qword [rdi+AE_FCOUNT]
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret

; Resolve local branches. Two passes: validate all, then write all.
; Displacement is relative to the instruction address, not PC+4.
a64_resolve_branches:
    xor r10d,r10d
.pass:
    xor r11d,r11d
.next:
    cmp r11,[rdi+AE_FCOUNT]
    jae .end_pass
    imul rax,r11,AE_FIX_SIZE
    add rax,[rdi+AE_FIX]
    mov r8,[rax]
    mov r9,[rax+8]
    cmp dword [rax+16],AE_EXTERNAL_CALL
    je .external
    cmp dword [rax+16],AE_COND
    ja .bad
    cmp r9,[rdi+AE_LCOUNT]
    jae .bad
    mov rcx,[rdi+AE_LABELS]
    mov rcx,[rcx+r9*8]
    cmp rcx,[rdi+AE_LEN]
    ja .bad
    cmp r8,[rdi+AE_LEN]
    jae .bad
    sub rcx,r8
    test cl,3
    jnz .bad
    sar rcx,2
    mov edx,[rax+20]
    cmp dword [rax+16],AE_COND
    je .conditional
    cmp rcx,-33554432
    jl .bad
    cmp rcx,33554431
    jg .bad
    and ecx,0x03ffffff
    jmp .patch
.conditional:
    cmp rcx,-262144
    jl .bad
    cmp rcx,262143
    jg .bad
    and ecx,0x7ffff
    shl ecx,5
.patch:
    or edx,ecx
    test r10d,r10d
    jz .advance
    mov rax,[rdi+AE_BUF]
    mov [rax+r8],edx
    jmp .advance
.external:
    ; A local resolver must leave external instruction and relocation intact.
    cmp r8,[rdi+AE_LEN]
    jae .bad
    test r8b,3
    jnz .bad
    mov ecx,r9d
    cmp rcx,r9
    jne .bad
    cmp dword [rax+20],0x94000000
    jne .bad
    mov rax,[rdi+AE_BUF]
    cmp dword [rax+r8],0x94000000
    jne .bad
.advance:
    inc r11
    jmp .next
.end_pass:
    test r10d,r10d
    jnz .done
    inc r10d
    jmp .pass
.done:
    xor eax,eax
    ret
.bad:
    mov eax,-1
    ret
%endif
