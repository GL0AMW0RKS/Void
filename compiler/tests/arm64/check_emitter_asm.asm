BITS 64
default rel
section .text
%include "compiler/state/arm64/emitter.inc"
%include "compiler/tests/arm64/nasm_oracle.inc"
%macro EMIT 5
    lea rdi,[emitter]
    mov rsi,%2
    mov rdx,%3
    mov rcx,%4
    call %1
    CHECK eax,%5
%endmacro
TEST_ENTRY
    lea rdi,[emitter]
    call a64_new_label
    CHECK rax,0
    lea rdi,[emitter]
    call a64_new_label
    CHECK rax,1
    EMIT a64_bind_label,0,0,0,0
    EMIT a64_bind_label,0,0,0,-1
    EMIT a64_emit_branch,1,AE_B,0,0
    OPERAND a64_emit_rrr,2,3,4,0x8b000000,0
    CHECK dword [words+4],0x8b040062
    OPERAND a64_emit_rrr,32,0,0,0x8b000000,-1
    EMIT a64_emit_imm64,7,0x123456789abcdef0,0,0
    CHECK dword [words+8],0xd29bde07
    CHECK dword [words+12],0xf2b35787
    CHECK dword [words+16],0xf2cacf07
    CHECK dword [words+20],0xf2e24687
    EMIT a64_emit_branch,0,AE_COND,1,0
    EMIT a64_resolve_branches,0,0,0,-1
    CHECK dword [words],0x14000000
    CHECK dword [words+24],0x54000001
    EMIT a64_bind_label,1,0,0,0
    EMIT a64_emit_word,0xd65f03c0,0,0,0
    EMIT a64_resolve_branches,0,0,0,0
    CHECK dword [words],0x14000007
    CHECK dword [words+24],0x54ffff41
    EMIT a64_resolve_branches,0,0,0,0
    mov rax,[emitter+AE_LEN]
    mov [emitter+AE_CAP],rax
    EMIT a64_emit_word,0,0,0,-1
    EMIT a64_emit_imm64,0,0,0,-1
    EMIT a64_emit_branch,0,AE_BL,0,-1
    CHECK qword [emitter+AE_FCOUNT],2
    TEST_DONE success
section .data
align 8
emitter: dq words,256,0,labels,4,0,fixes,8,0
success: db "PASS: dynamic emission, forward/backward branches, atomic failure and capacity checks (NASM oracle)",0
section .bss
align 8
words: resd 64
labels: resq 4
fixes: resb 8*AE_FIX_SIZE
TEST_STACK_NOTE
