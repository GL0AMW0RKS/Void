BITS 64
default rel
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/state/arm64/cfg_select.inc"
%include "compiler/tests/arm64/nasm_oracle.inc"
%macro COMPILE 0
    lea rdi,[ir]
    lea rsi,[emitter]
    lea rdx,[scratch]
    mov ecx,4
    call si_compile_cfg
%endmacro
TEST_ENTRY
    COMPILE
    CHECK eax,0
    CHECK qword [emitter+AE_LCOUNT],3
    CHECK qword [emitter+AE_FCOUNT],3
    CHECK qword [labels],4
    mov rcx,[labels+16]
    mov rax,[labels+8]
    sub rax,rcx
    add rax,8
    sar rax,2
    and eax,0x7ffff
    shl eax,5
    or eax,0x54000001
    lea rdx,[code]
    CHECK dword [rdx+rcx-8],eax
    CHECK dword [rdx+rcx-4],0x14000001
    mov rax,[emitter+AE_LEN]
    CHECK dword [rdx+rax-4],0xd65f03c0
    mov qword [emitter+AE_LEN],0
    mov qword [emitter+AE_LCOUNT],0
    mov qword [emitter+AE_FCOUNT],0
    mov qword [records+6*SI_RECORD+24],0
    COMPILE
    CHECK_NE eax,0
    CHECK qword [emitter+AE_LEN],0
    CHECK qword [emitter+AE_LCOUNT],0
    CHECK qword [emitter+AE_FCOUNT],0
    mov qword [records+6*SI_RECORD+24],2
    mov qword [records+7*SI_RECORD+8],1
    COMPILE
    CHECK_NE eax,0
    CHECK qword [emitter+AE_LEN],0
    TEST_DONE success
section .data
align 8
ir: dq records,9,9,2,3
emitter: dq code,512,0,labels,3,0,fixes,8,0
%macro REC 5
dd %1,%2
dq %3,%4,%5
%endmacro
records:
REC SI_BLOCK,0,0,0,0
REC SI_CONST,0,3,0,0
REC SI_CONST,1,1,0,0
REC SI_JUMP,0,1,0,0
REC SI_BLOCK,0,1,0,0
REC SI_SUB,0,0,1,0
REC SI_BRANCH,0,0,1,2
REC SI_BLOCK,0,2,0,0
REC SI_RETURN,0,0,0,0
success: db "PASS: multi-block CFG emission, backward branch and rejection checks (NASM oracle)",0
section .bss
align 8
code: resd 128
labels: resq 3
fixes: resq 24
scratch: resb 4
TEST_STACK_NOTE
